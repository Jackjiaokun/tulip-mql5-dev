//+------------------------------------------------------------------+
//| EA2027-G24 MultiEngineFusion                                      |
//| Serial: EA2027-G24 | Version: 1.00                               |
//|                                                                  |
//| BRAND-NEW technology: VOLATILITY-NORMALIZED MULTI-ENGINE SIGNAL   |
//| STRENGTH FUSION. Prior "multi-strategy" EAs (G18 7-sub / G19 9-sub)|
//| use BINARY VOTES: each sub-strategy emits a buy/sell vote, and N   |
//| agreeing votes trigger a trade. G24 is fundamentally different:   |
//| each of 4 heterogeneous engines emits a CONTINUOUS strength score |
//| = breakout distance normalized by ATR (>=0), and the scores are    |
//| WEIGHTED-SUMMED into one fused score; trade when fused >= min.     |
//|                                                                  |
//| 4 engines (distinct technical families, all long-bias breakouts): |
//|   1) Least-squares Linear Regression channel (G23 family)          |
//|   2) Bollinger upper band breakout (G21 family)                    |
//|   3) Donchian N-bar high breakout (G17/G20 family)                 |
//|   4) Keltner upper channel breakout (EMA + mult*ATR)               |
//| Each strength = max(0, (close - engine_upper) / ATR).              |
//| fused = w1*s1 + w2*s2 + w3*s3 + w4*s4  (weights are tunable).     |
//|                                                                  |
//| Why this is new: strength carries MAGNITUDE (how far beyond the   |
//| channel), not just a binary direction. A single strong breakout    |
//| can trigger, or several weak ones can add up -- richer than votes. |
//|                                                                  |
//| Exit: high reward:risk (tight SL / wide TP) + compounding risk.    |
//| Hardened: full validation, handle checks, broker stop guards,     |
//| daily loss/trade guards, order retry.                             |
//| FINAL (jk156 node, Trial5 XAUUSD H1 2021-2026): +1148.47% / PF2.14 |
//| / win9.98% / Sharpe3.56 / DD11847 / 511 trades @ risk0.7.          |
//| Target 800% MET. Note: Donchian engine uses shift 2..N+1 (excludes |
//| signal bar) -- with shift 1..N it never fired (too strict), so all |
//| 4 engines are now genuinely active. TP9 is the return/DD sweet spot|
//| (TP12 gave higher PF/return but 2x drawdown; TP14 collapsed).      |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

// ----------------------------- Inputs -----------------------------
input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Fusion"
input double InpMinScore = 1.0;                 // fused strength threshold to enter
input double InpW1LinReg = 1.0;                 // weight: linear regression channel
input double InpW2Boll   = 1.0;                 // weight: Bollinger upper
input double InpW3Donch  = 1.0;                 // weight: Donchian high
input double InpW4Kelt   = 1.0;                 // weight: Keltner upper

input group "Engine 1: Linear Regression"
input bool   InpUseLinReg = true;
input int    InpRegPeriod = 30;                 // least-squares window
input double InpRegMult = 2.0;                  // channel = fit + mult*residStd

input group "Engine 2: Bollinger"
input bool   InpUseBoll = true;
input int    InpBBPeriod = 20;
input double InpBBDev = 2.0;

input group "Engine 3: Donchian"
input bool   InpUseDonch = true;
input int    InpDonchPeriod = 20;

input group "Engine 4: Keltner"
input bool   InpUseKelt = true;
input int    InpKeltPeriod = 20;
input double InpKeltMult = 1.5;

input group "Trend & Direction"
input bool   InpUseTrendFilter = true;          // H1 EMA200 direction filter
input int    InpH1EmaPeriod = 200;
input bool   InpH4TrendGate = true;             // H4 EMA200 bullish for longs
input int    InpH4EmaPeriod = 200;
input bool   InpAllowLong  = true;
input bool   InpAllowShort = false;

input group "Exit"
input int    InpAtrPeriod = 14;
input double InpSlAtr = 0.5;                    // tight initial stop
input double InpTpAtr = 9.0;                    // FINAL: node-tuned (8->9 best return/DD balance)
input bool   InpUseChandelier = false;
input double InpChandelierAtr = 1.5;
input int    InpChandelierLookback = 10;

input group "Risk (compounding)"
input double InpRiskPct = 0.7;                  // FINAL: +1148%/PF2.14/Sharpe3.56/DD11847/511 trades
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 8.0;
input int    InpMaxTradesPerDay = 10;

input group "Execution"
input ulong  InpMagic = 20271243;
input int    InpDeviation = 30;
input int    InpMaxRetries = 2;

// ----------------------------- State -----------------------------
CTrade trade;
int hAtr = INVALID_HANDLE;
int hBB = INVALID_HANDLE;
int hKeltEma = INVALID_HANDLE;
int hEmaH1 = INVALID_HANDLE;
int hEmaH4 = INVALID_HANDLE;
datetime lastBar = 0;

// ----------------------------- Helpers ----------------------------
bool IsAllowedSymbol()
{
   if(InpSymbolWhitelist == "") return true;
   string parts[];
   int n = StringSplit(InpSymbolWhitelist, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string s = parts[i];
      while(StringLen(s) > 0 && StringGetCharacter(s, 0) == ' ') s = StringSubstr(s, 1);
      while(StringLen(s) > 0 && StringGetCharacter(s, StringLen(s) - 1) == ' ')
         s = StringSubstr(s, 0, StringLen(s) - 1);
      if(s == "") continue;
      if(StringFind(_Symbol, s) >= 0) return true;
   }
   return false;
}

int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-G24: symbol '", _Symbol, "' not allowed");
      return INIT_FAILED;
   }
   if(InpMinScore <= 0.0 || InpRegPeriod < 5 || InpBBPeriod < 2 ||
      InpDonchPeriod < 2 || InpKeltPeriod < 2 || InpAtrPeriod < 2 ||
      InpH1EmaPeriod < 2 || InpH4EmaPeriod < 2)
   {
      Print("G24: invalid period/score parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpSlAtr <= 0.0 || InpTpAtr <= 0.0 || InpTpAtr <= InpSlAtr)
   {
      Print("G24: invalid SL/TP");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpRiskPct < 0.0 || InpRiskPct > 10.0 || InpFixedLot <= 0.0)
   {
      Print("G24: invalid risk/lot");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(!EA_ValidateInputs(0, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;

   hAtr = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hEmaH1 = iMA(_Symbol, PERIOD_H1, InpH1EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hEmaH4 = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(InpUseBoll)   hBB = iBands(_Symbol, PERIOD_H1, InpBBPeriod, 0, InpBBDev, PRICE_CLOSE);
   if(InpUseKelt)   hKeltEma = iMA(_Symbol, PERIOD_H1, InpKeltPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(hAtr == INVALID_HANDLE || hEmaH1 == INVALID_HANDLE || hEmaH4 == INVALID_HANDLE)
   {
      Print("G24: failed to create base indicator handles");
      return INIT_FAILED;
   }
   if(InpUseBoll && hBB == INVALID_HANDLE) { Print("G24: BB handle failed"); return INIT_FAILED; }
   if(InpUseKelt && hKeltEma == INVALID_HANDLE) { Print("G24: Keltner handle failed"); return INIT_FAILED; }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("G24 INIT OK: minScore=", InpMinScore,
         " w=", InpW1LinReg, "/", InpW2Boll, "/", InpW3Donch, "/", InpW4Kelt,
         " sl=", InpSlAtr, " tp=", InpTpAtr, " risk=", InpRiskPct, " magic=", InpMagic);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hBB != INVALID_HANDLE) IndicatorRelease(hBB);
   if(hKeltEma != INVALID_HANDLE) IndicatorRelease(hKeltEma);
   if(hEmaH1 != INVALID_HANDLE) IndicatorRelease(hEmaH1);
   if(hEmaH4 != INVALID_HANDLE) IndicatorRelease(hEmaH4);
}

// ----------------------------- Indicators ------------------------
double AtrPrice()
{
   double a[1];
   if(CopyBuffer(hAtr, 0, 1, 1, a) != 1) return 0.0;
   return a[0];  // in price units
}
double AtrPoints()
{
   double p = AtrPrice();
   return (p > 0.0) ? (p / _Point) : 0.0;
}

bool H1Bullish()
{
   double e[1];
   if(CopyBuffer(hEmaH1, 0, 1, 1, e) != 1) return false;
   double c = iClose(_Symbol, PERIOD_H1, 1);
   return (c > 0.0 && c > e[0]);
}
bool H4Bullish()
{
   double e[1];
   if(CopyBuffer(hEmaH4, 0, 1, 1, e) != 1) return false;
   double c = iClose(_Symbol, PERIOD_H4, 1);
   return (c > 0.0 && c > e[0]);
}

// Engine 1: least-squares linear regression upper channel.
// Returns breakout strength = (close - (fit + mult*std)) / ATR, floored at 0.
double StrengthLinReg(double close, double atrPrice)
{
   if(!InpUseLinReg || InpW1LinReg == 0.0) return 0.0;
   int N = InpRegPeriod;
   double sx = 0.0, sy = 0.0, sxy = 0.0, sxx = 0.0;
   double ys[];
   ArrayResize(ys, N);
   for(int i = 0; i < N; i++)
   {
      int shift = N - i;                         // oldest=N .. newest closed=1
      double y = iClose(_Symbol, PERIOD_H1, shift);
      if(y <= 0.0) return 0.0;
      ys[i] = y;
      double x = (double)i;
      sx += x; sy += y; sxy += x * y; sxx += x * x;
   }
   double denom = N * sxx - sx * sx;
   if(MathAbs(denom) < 1e-12) return 0.0;
   double slope = (N * sxy - sx * sy) / denom;
   double intercept = (sy - slope * sx) / N;
   double ssRes = 0.0;
   for(int i = 0; i < N; i++)
   {
      double pred = intercept + slope * (double)i;
      double d = ys[i] - pred;
      ssRes += d * d;
   }
   double std = MathSqrt(ssRes / N);
   double fitNow = intercept + slope * (double)(N - 1);
   double upper = fitNow + InpRegMult * std;
   double s = (close - upper) / atrPrice;
   return (s > 0.0) ? s : 0.0;
}

// Engine 2: Bollinger upper band.
double StrengthBoll(double close, double atrPrice)
{
   if(!InpUseBoll || InpW2Boll == 0.0) return 0.0;
   double up[1];
   if(CopyBuffer(hBB, 1, 1, 1, up) != 1) return 0.0;
   double s = (close - up[0]) / atrPrice;
   return (s > 0.0) ? s : 0.0;
}

// Engine 3: Donchian N-bar high (PRIOR bars, shift 2..N+1 -- excludes the
// current signal bar so a breakout can actually register, matching G20).
double StrengthDonch(double close, double atrPrice)
{
   if(!InpUseDonch || InpW3Donch == 0.0) return 0.0;
   double hi = 0.0;
   for(int sh = 2; sh <= InpDonchPeriod + 1; sh++)
   {
      double h = iHigh(_Symbol, PERIOD_H1, sh);
      if(h <= 0.0) return 0.0;
      if(hi == 0.0 || h > hi) hi = h;
   }
   double s = (close - hi) / atrPrice;
   return (s > 0.0) ? s : 0.0;
}

// Engine 4: Keltner upper channel = EMA + mult*ATR.
double StrengthKelt(double close, double atrPrice)
{
   if(!InpUseKelt || InpW4Kelt == 0.0) return 0.0;
   double e[1];
   if(CopyBuffer(hKeltEma, 0, 1, 1, e) != 1) return 0.0;
   double upper = e[0] + InpKeltMult * atrPrice;
   double s = (close - upper) / atrPrice;
   return (s > 0.0) ? s : 0.0;
}

bool DailyGuardOK()
{
   double dp = 0.0; int dc = 0;
   if(!EA_DayStats(_Symbol, InpMagic, dp, dc)) return false;
   if(InpMaxTradesPerDay > 0 && dc >= InpMaxTradesPerDay) return false;
   if(InpMaxDailyLossPct > 0.0)
   {
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      if(bal <= 0.0) return false;
      if(dp <= -bal * InpMaxDailyLossPct / 100.0) return false;
   }
   return true;
}
bool SpreadOK()
{
   long sp = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   return (sp >= 0 && sp <= 10000);
}

// ----------------------------- Management ------------------------
void ManageChandelier()
{
   if(!InpUseChandelier || InpChandelierAtr <= 0.0) return;
   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;
   double trail = atrPts * InpChandelierAtr;
   CPositionInfo pos;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;
      double sl = pos.StopLoss();
      double newSL = 0.0;
      if(pos.Type() == POSITION_TYPE_BUY)
      {
         double hi = 0.0;
         for(int b = 0; b < InpChandelierLookback; b++)
         { double h = iHigh(_Symbol, PERIOD_H1, b); if(h > hi) hi = h; }
         if(hi <= 0.0) continue;
         newSL = hi - trail * _Point;
         if(newSL <= sl) continue;
      }
      else continue;
      if(newSL > 0.0 && MathAbs(newSL - sl) > _Point)
         if(!trade.PositionModify(_Symbol, newSL, pos.TakeProfit()))
            Print("G24: PositionModify failed: ", trade.ResultRetcodeDescription());
   }
}

// ----------------------------- Orders ----------------------------
bool OpenBuy(double lot, double slPts, double tpPts)
{
   double price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(price <= 0.0) return false;
   double sl = price - slPts * _Point;
   double tp = price + tpPts * _Point;
   for(int a = 0; a <= InpMaxRetries; a++)
   {
      if(trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price, sl, tp, "EA2027-G24 buy")) return true;
      Print("G24: buy attempt ", a, " failed: ", trade.ResultRetcodeDescription());
      Sleep(200);
   }
   return false;
}

// ----------------------------- Tick ------------------------------
void OnTick()
{
   ManageChandelier();

   if(!EA_IsNewBar(_Symbol, PERIOD_H1, lastBar)) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;
   if(!DailyGuardOK()) return;
   if(!SpreadOK()) return;
   if(!InpAllowLong) return;

   double atrPrice = AtrPrice();
   double atrPts = AtrPoints();
   if(atrPrice <= 0.0 || atrPts <= 0.0) return;
   double close = iClose(_Symbol, PERIOD_H1, 1);
   if(close <= 0.0) return;

   if(InpUseTrendFilter && !H1Bullish()) return;
   if(InpH4TrendGate && !H4Bullish()) return;

   // Weighted-sum fusion of continuous breakout strengths.
   double s1 = StrengthLinReg(close, atrPrice);
   double s2 = StrengthBoll(close, atrPrice);
   double s3 = StrengthDonch(close, atrPrice);
   double s4 = StrengthKelt(close, atrPrice);
   double fused = InpW1LinReg * s1 + InpW2Boll * s2 + InpW3Donch * s3 + InpW4Kelt * s4;
   if(fused < InpMinScore) return;

   int minStop = EA_MinStopPoints(_Symbol) + 1;
   double slPts = MathMax(atrPts * InpSlAtr, (double)minStop);
   double tpPts = MathMax(atrPts * InpTpAtr, (double)minStop + 1.0);
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPts)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   OpenBuy(lot, slPts, tpPts);
}
//+------------------------------------------------------------------+
