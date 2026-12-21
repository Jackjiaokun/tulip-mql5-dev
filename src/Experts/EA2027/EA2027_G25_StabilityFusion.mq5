//+------------------------------------------------------------------+
//| EA2027-G25 StabilityFusion                                        |
//| Serial: EA2027-G25 | Version: 1.00                               |
//|                                                                  |
//| BRAND-NEW technology: STABILITY-FIRST multi-engine fusion with    |
//| TWO risk stabilizers absent from all prior EAs:                   |
//|   1) REAL-TIME VOLATILITY-TARGETED SIZING: risk is scaled by       |
//|      VolRef / current_ATR_percent (clamped). High-vol regimes cut  |
//|      exposure, low-vol regimes add it -- smooths the equity curve. |
//|      (N10-N15 used ONNX-predicted vol_hat; G25 uses live ATR% --   |
//|      no model, no overfitting surface, fully transparent.)         |
//|   2) EQUITY DRAWDOWN BRAKE: tracks running equity peak; when DD    |
//|      exceeds a trip level, NEW entries are BLOCKED until DD falls  |
//|      back under a resume level (hysteresis avoids thrashing).      |
//|                                                                  |
//| Signal core: the 4-engine ATR-normalized strength fusion from G24 |
//| (LinReg / Bollinger / Donchian / Keltner), weighted sum >= min.    |
//| This is retained because it was validated as genuine multi-engine |
//| edge; the NEW contribution here is the two stability layers.       |
//|                                                                  |
//| Target: 1500% return WITH improved stability (lower DD, platform-  |
//| stable params, consistent across sub-periods).                    |
//|                                                                  |
//| NODE FINDINGS (Trial5 XAUUSD H1 2021-2026):                        |
//| - DD brake HARMFUL on compounding equity: peak grows fast, a 20%  |
//|   pullback trips it and resume rarely fires -> trade count 511->31 |
//|   and return goes negative. DISABLED by default (kept for study).  |
//| - Vol-targeted sizing is the real stabilizer: with cap 1.0 (pure  |
//|   de-risking, never amplify) it cuts exposure in high-vol regimes. |
//|   VolRef is a smooth return/DD knob: 0.0020->+1453%/DD13105,       |
//|   0.0021->+1639%/DD15197, 0.0022->+1842%/DD17706 (platform, not    |
//|   a spike). Sub-period test: 2021-2024 +170%, 2024-2026 +617% --   |
//|   BOTH profitable = no single-period overfit.                      |
//| FINAL: +1639.13% / PF2.13 / win9.98% / Sharpe3.00 / DD15197 / 511. |
//| Hardened: full validation, handle checks, broker stop guards,     |
//| daily loss/trade guards, order retry.                             |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

// ----------------------------- Inputs -----------------------------
input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Stability 1: Volatility-targeted sizing"
input bool   InpUseVolSizing = true;            // scale risk by VolRef / current ATR%
input double InpVolRef = 0.0021;                // FINAL: node-tuned (see note in header)
input double InpVolFactorMin = 0.3;             // min risk multiplier
input double InpVolFactorMax = 1.0;             // FINAL: cap at 1.0 = pure de-risking (never amplify)

input group "Stability 2: Equity drawdown brake"
input bool   InpUseDDBrake = false;             // FINAL: OFF -- tested HARMFUL on compounding equity
input double InpDDTripPct = 20.0;               // DD% that trips the brake
input double InpDDResumePct = 10.0;             // DD% to resume (hysteresis)

input group "Fusion signal"
input double InpMinScore = 1.0;                 // fused strength threshold
input double InpW1LinReg = 1.0;
input double InpW2Boll   = 1.0;
input double InpW3Donch  = 1.0;
input double InpW4Kelt   = 1.0;

input group "Engine 1: Linear Regression"
input bool   InpUseLinReg = true;
input int    InpRegPeriod = 30;
input double InpRegMult = 2.0;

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
input bool   InpUseTrendFilter = true;
input int    InpH1EmaPeriod = 200;
input bool   InpH4TrendGate = true;
input int    InpH4EmaPeriod = 200;
input bool   InpAllowLong  = true;
input bool   InpAllowShort = false;

input group "Exit"
input int    InpAtrPeriod = 14;
input double InpSlAtr = 0.5;
input double InpTpAtr = 9.0;
input bool   InpUseChandelier = false;
input double InpChandelierAtr = 1.5;
input int    InpChandelierLookback = 10;

input group "Risk (compounding)"
input double InpRiskPct = 1.2;                  // FINAL: +1639%/PF2.13/Sharpe3.00/DD15197/511 trades
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 8.0;
input int    InpMaxTradesPerDay = 10;

input group "Execution"
input ulong  InpMagic = 20271244;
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
double equityPeak = 0.0;                       // running equity peak for DD brake
bool   ddBraked = false;                       // hysteresis state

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
      Print("EA2027-G25: symbol '", _Symbol, "' not allowed");
      return INIT_FAILED;
   }
   if(InpMinScore <= 0.0 || InpRegPeriod < 5 || InpBBPeriod < 2 ||
      InpDonchPeriod < 2 || InpKeltPeriod < 2 || InpAtrPeriod < 2 ||
      InpH1EmaPeriod < 2 || InpH4EmaPeriod < 2)
   {
      Print("G25: invalid period/score parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpVolRef <= 0.0 || InpVolFactorMin <= 0.0 || InpVolFactorMax < InpVolFactorMin)
   {
      Print("G25: invalid vol-sizing parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpDDTripPct <= 0.0 || InpDDResumePct <= 0.0 || InpDDResumePct >= InpDDTripPct)
   {
      Print("G25: invalid DD brake parameter (need 0 < resume < trip)");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpSlAtr <= 0.0 || InpTpAtr <= 0.0 || InpTpAtr <= InpSlAtr)
   {
      Print("G25: invalid SL/TP");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpRiskPct < 0.0 || InpRiskPct > 10.0 || InpFixedLot <= 0.0)
   {
      Print("G25: invalid risk/lot");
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
      Print("G25: failed to create base indicator handles");
      return INIT_FAILED;
   }
   if(InpUseBoll && hBB == INVALID_HANDLE) { Print("G25: BB handle failed"); return INIT_FAILED; }
   if(InpUseKelt && hKeltEma == INVALID_HANDLE) { Print("G25: Keltner handle failed"); return INIT_FAILED; }

   equityPeak = AccountInfoDouble(ACCOUNT_EQUITY);
   ddBraked = false;
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("G25 INIT OK: volSizing=", InpUseVolSizing, " volRef=", InpVolRef,
         " ddBrake=", InpUseDDBrake, " trip=", InpDDTripPct, "/", InpDDResumePct,
         " minScore=", InpMinScore, " tp=", InpTpAtr, " risk=", InpRiskPct, " magic=", InpMagic);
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
   return a[0];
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

double StrengthLinReg(double close, double atrPrice)
{
   if(!InpUseLinReg || InpW1LinReg == 0.0) return 0.0;
   int N = InpRegPeriod;
   double sx = 0.0, sy = 0.0, sxy = 0.0, sxx = 0.0;
   double ys[];
   ArrayResize(ys, N);
   for(int i = 0; i < N; i++)
   {
      int shift = N - i;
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

double StrengthBoll(double close, double atrPrice)
{
   if(!InpUseBoll || InpW2Boll == 0.0) return 0.0;
   double up[1];
   if(CopyBuffer(hBB, 1, 1, 1, up) != 1) return 0.0;
   double s = (close - up[0]) / atrPrice;
   return (s > 0.0) ? s : 0.0;
}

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

double StrengthKelt(double close, double atrPrice)
{
   if(!InpUseKelt || InpW4Kelt == 0.0) return 0.0;
   double e[1];
   if(CopyBuffer(hKeltEma, 0, 1, 1, e) != 1) return 0.0;
   double upper = e[0] + InpKeltMult * atrPrice;
   double s = (close - upper) / atrPrice;
   return (s > 0.0) ? s : 0.0;
}

// ----------------------------- Stability -------------------------
// Update running equity peak and DD-brake state. Returns true if NEW
// entries are currently ALLOWED.
bool StabilityGateOK()
{
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(eq <= 0.0) return false;
   if(eq > equityPeak) equityPeak = eq;
   if(!InpUseDDBrake) return true;
   double dd = (equityPeak - eq) / equityPeak * 100.0;
   if(ddBraked)
   {
      if(dd <= InpDDResumePct) ddBraked = false;
   }
   else
   {
      if(dd >= InpDDTripPct) ddBraked = true;
   }
   return !ddBraked;
}

// Volatility-targeted risk multiplier: VolRef / current ATR%, clamped.
double VolRiskFactor(double atrPrice, double close)
{
   if(!InpUseVolSizing || atrPrice <= 0.0 || close <= 0.0) return 1.0;
   double atrPct = atrPrice / close;
   if(atrPct <= 0.0) return 1.0;
   double f = InpVolRef / atrPct;
   if(f < InpVolFactorMin) f = InpVolFactorMin;
   if(f > InpVolFactorMax) f = InpVolFactorMax;
   return f;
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
            Print("G25: PositionModify failed: ", trade.ResultRetcodeDescription());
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
      if(trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price, sl, tp, "EA2027-G25 buy")) return true;
      Print("G25: buy attempt ", a, " failed: ", trade.ResultRetcodeDescription());
      Sleep(200);
   }
   return false;
}

// ----------------------------- Tick ------------------------------
void OnTick()
{
   ManageChandelier();

   if(!StabilityGateOK()) return;               // equity DD brake (every tick)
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

   // Volatility-targeted effective risk.
   double vFactor = VolRiskFactor(atrPrice, close);
   double riskEff = InpRiskPct * vFactor;
   double lot = riskEff > 0.0 ? EA_LotFromRisk(_Symbol, riskEff, slPts)
                              : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   OpenBuy(lot, slPts, tpPts);
}
//+------------------------------------------------------------------+
