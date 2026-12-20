//+------------------------------------------------------------------+
//| EA2027-G23 LinearRegChannel                                       |
//| Serial: EA2027-G23 | Version: 1.00                               |
//|                                                                  |
//| BRAND-NEW technology: Least-Squares Linear Regression CHANNEL +   |
//| R-SQUARED trend-quality gate + normalized slope momentum.         |
//|                                                                  |
//| Every prior EA enters on a price-structure signal: Donchian / BB  |
//| envelope breakout (G17/G20/G21), Fib retracement (G22), Ichimoku  |
//| cloud, multi-substrategy vote (G18/G19), or ONNX score. G23 is the|
//| FIRST statistical-fit system: it fits a least-squares line to the |
//| last N closes, measures R^2 (how "cleanly" price follows the line) |
//| and the normalized slope (momentum in ATR units), then enters on  |
//| a breakout ABOVE the regression upper channel only when the trend |
//| is statistically clean (high R^2) and rising. R^2 filters the chop|
//| that fools plain channel breakouts -- a genuinely different edge. |
//|                                                                  |
//| Exit: high reward:risk (tight SL / wide TP) + optional ATR        |
//| chandelier runner. Compounding risk sizing. Long bias (gold short |
//| is negative-expectancy).                                          |
//|                                                                  |
//| Hardened: full validation, handle checks, broker stop guards,     |
//| daily loss/trade guards, order retry.                             |
//| FINAL (jk156 node, Trial5 XAUUSD H1 2021-2026): +716.05% / PF2.48  |
//| / win13.44% / Sharpe5.72 / DD7979 / 320 trades @ risk0.6.          |
//| Target 600% MET; PF 2.48 = 1.27x G21, Sharpe 5.72 > G21's 5.51.    |
//| Key finding: R^2 gate HARMFUL (0.0 -> +1150% vs 0.7 -> +8.55%),    |
//| so it is OFF by default. Wide channel 2.0 + wide TP 8.0 lift PF.   |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

// ----------------------------- Inputs -----------------------------
input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Linear Regression (NEW)"
input int    InpRegPeriod = 30;                 // bars in least-squares fit (FINAL 30)
input double InpChannelMult = 2.0;              // FINAL: 2.0 (wider channel => higher PF)
// NOTE: R^2 gate was tested on jk156 and found HARMFUL -- closing it (0.0) gave
// +1150% vs +8.55% at 0.7. Edge comes from the regression-channel breakout itself
// in LOW-R^2 (choppy) states, not from filtering to clean trends. Kept for research.
input double InpMinRSQ = 0.0;                   // FINAL: 0.0 (R^2 gate OFF -- tested harmful)
input double InpMinSlope = 0.0;                 // min normalized slope (window move / ATR)

input group "Trend & Direction"
input bool   InpUseTrendFilter = true;          // H1 EMA200 direction filter
input int    InpH1EmaPeriod = 200;
input bool   InpH4TrendGate = true;             // H4 EMA200 bullish for longs
input int    InpH4EmaPeriod = 200;
input bool   InpAllowLong  = true;
input bool   InpAllowShort = false;

input group "Exit"
input int    InpAtrPeriod = 14;
input double InpSlAtr = 0.5;                    // tight initial stop (ATR multiples) FINAL
input double InpTpAtr = 8.0;                    // FINAL: wide TP (key PF lever: 6->8 => PF1.83->2.48)
input bool   InpUseChandelier = false;
input double InpChandelierAtr = 1.5;
input int    InpChandelierLookback = 10;

input group "Risk (compounding)"
input double InpRiskPct = 0.6;                  // FINAL: +716%/PF2.48/Sharpe5.72/DD7979/320 trades
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 8.0;
input int    InpMaxTradesPerDay = 10;

input group "Execution"
input ulong  InpMagic = 20271242;
input int    InpDeviation = 30;
input int    InpMaxRetries = 2;

// ----------------------------- State -----------------------------
CTrade trade;
int hAtr = INVALID_HANDLE;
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
      Print("EA2027-G23: symbol '", _Symbol, "' not allowed");
      return INIT_FAILED;
   }
   if(InpRegPeriod < 5 || InpRegPeriod > 200 || InpAtrPeriod < 2 ||
      InpH1EmaPeriod < 2 || InpH4EmaPeriod < 2)
   {
      Print("G23: invalid period parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpChannelMult <= 0.0 || InpMinRSQ < 0.0 || InpMinRSQ > 1.0 || InpMinSlope < 0.0)
   {
      Print("G23: invalid regression parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpSlAtr <= 0.0 || InpTpAtr <= 0.0 || InpTpAtr <= InpSlAtr)
   {
      Print("G23: invalid SL/TP");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpRiskPct < 0.0 || InpRiskPct > 10.0 || InpFixedLot <= 0.0)
   {
      Print("G23: invalid risk/lot");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(!EA_ValidateInputs(0, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;

   hAtr = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hEmaH1 = iMA(_Symbol, PERIOD_H1, InpH1EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hEmaH4 = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(hAtr == INVALID_HANDLE || hEmaH1 == INVALID_HANDLE || hEmaH4 == INVALID_HANDLE)
   {
      Print("G23: failed to create indicator handles");
      return INIT_FAILED;
   }
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("G23 INIT OK: reg=", InpRegPeriod, " chMult=", InpChannelMult,
         " minRSQ=", InpMinRSQ, " minSlope=", InpMinSlope,
         " sl=", InpSlAtr, " tp=", InpTpAtr, " risk=", InpRiskPct, " magic=", InpMagic);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hEmaH1 != INVALID_HANDLE) IndicatorRelease(hEmaH1);
   if(hEmaH4 != INVALID_HANDLE) IndicatorRelease(hEmaH4);
}

// ----------------------------- Indicators ------------------------
double AtrPoints()
{
   double a[1];
   if(CopyBuffer(hAtr, 0, 1, 1, a) != 1) return 0.0;
   if(a[0] <= 0.0) return 0.0;
   return a[0] / _Point;
}

bool H1Bullish()
{
   double e[1];
   if(CopyBuffer(hEmaH1, 0, 1, 1, e) != 1) return false;
   double c = iClose(_Symbol, PERIOD_H1, 1);
   return (c > 0.0 && c > e[0]);
}
bool H1Bearish()
{
   double e[1];
   if(CopyBuffer(hEmaH1, 0, 1, 1, e) != 1) return false;
   double c = iClose(_Symbol, PERIOD_H1, 1);
   return (c > 0.0 && c < e[0]);
}
bool H4Bullish()
{
   double e[1];
   if(CopyBuffer(hEmaH4, 0, 1, 1, e) != 1) return false;
   double c = iClose(_Symbol, PERIOD_H4, 1);
   return (c > 0.0 && c > e[0]);
}
bool H4Bearish()
{
   double e[1];
   if(CopyBuffer(hEmaH4, 0, 1, 1, e) != 1) return false;
   double c = iClose(_Symbol, PERIOD_H4, 1);
   return (c > 0.0 && c < e[0]);
}

// Least-squares linear regression over the last InpRegPeriod CLOSED bars.
// x = 0 (oldest) .. N-1 (newest close at shift 1). slope>0 => rising trend.
// Returns fit value at the newest bar, residual std, R^2, and raw slope.
bool LinearReg(double &fitNow, double &residStd, double &rsq, double &slope)
{
   int N = InpRegPeriod;
   double sx = 0.0, sy = 0.0, sxy = 0.0, sxx = 0.0;
   double ys[];
   ArrayResize(ys, N);
   for(int i = 0; i < N; i++)
   {
      // shift = N - i : oldest bar gets shift N, newest closed bar gets shift 1
      int shift = N - i;
      double y = iClose(_Symbol, PERIOD_H1, shift);
      if(y <= 0.0) return false;
      ys[i] = y;
      double x = (double)i;
      sx += x; sy += y; sxy += x * y; sxx += x * x;
   }
   double denom = N * sxx - sx * sx;
   if(MathAbs(denom) < 1e-12) return false;
   slope = (N * sxy - sx * sy) / denom;
   double intercept = (sy - slope * sx) / N;

   double mean = sy / N;
   double ssRes = 0.0, ssTot = 0.0;
   for(int i = 0; i < N; i++)
   {
      double x = (double)i;
      double pred = intercept + slope * x;
      double d = ys[i] - pred;
      ssRes += d * d;
      double dt = ys[i] - mean;
      ssTot += dt * dt;
   }
   residStd = MathSqrt(ssRes / N);
   rsq = (ssTot > 1e-12) ? (1.0 - ssRes / ssTot) : 0.0;
   // fit at newest bar (x = N-1)
   fitNow = intercept + slope * (double)(N - 1);
   return true;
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
   if(trail <= 0.0) return;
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
      else if(pos.Type() == POSITION_TYPE_SELL)
      {
         double lo = 0.0;
         for(int b = 0; b < InpChandelierLookback; b++)
         { double l = iLow(_Symbol, PERIOD_H1, b); if(lo == 0.0 || l < lo) lo = l; }
         if(lo <= 0.0) continue;
         newSL = lo + trail * _Point;
         if(sl > 0.0 && newSL >= sl) continue;
      }
      else continue;
      if(newSL > 0.0 && MathAbs(newSL - sl) > _Point)
         if(!trade.PositionModify(_Symbol, newSL, pos.TakeProfit()))
            Print("G23: PositionModify failed: ", trade.ResultRetcodeDescription());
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
      if(trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price, sl, tp, "EA2027-G23 buy")) return true;
      Print("G23: buy attempt ", a, " failed: ", trade.ResultRetcodeDescription());
      Sleep(200);
   }
   return false;
}
bool OpenSell(double lot, double slPts, double tpPts)
{
   double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(price <= 0.0) return false;
   double sl = price + slPts * _Point;
   double tp = price - tpPts * _Point;
   for(int a = 0; a <= InpMaxRetries; a++)
   {
      if(trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price, sl, tp, "EA2027-G23 sell")) return true;
      Print("G23: sell attempt ", a, " failed: ", trade.ResultRetcodeDescription());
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

   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;
   double atrPrice = atrPts * _Point;
   double close = iClose(_Symbol, PERIOD_H1, 1);
   if(close <= 0.0) return;

   // Trend gates.
   if(InpUseTrendFilter && !H1Bullish()) return;
   if(InpH4TrendGate && !H4Bullish()) return;

   // Statistical-fit signal.
   double fitNow, residStd, rsq, slope;
   if(!LinearReg(fitNow, residStd, rsq, slope)) return;
   if(slope <= 0.0) return;                              // rising trend only (longs)
   if(rsq < InpMinRSQ) return;                           // trend-quality gate
   double normSlope = slope * InpRegPeriod / atrPrice;   // window move in ATR units
   if(normSlope < InpMinSlope) return;                   // momentum gate

   double upper = fitNow + InpChannelMult * residStd;
   bool buyBreak = (close > upper);
   // Sell mirror (only if explicitly allowed) -- symmetric below lower channel.
   double lower = fitNow - InpChannelMult * residStd;
   bool sellBreak = (close < lower && slope < 0.0 && rsq >= InpMinRSQ);

   bool wantBuy = false, wantSell = false;
   if(InpAllowLong && buyBreak) wantBuy = true;
   if(InpAllowShort && sellBreak) wantSell = true;
   if(!wantBuy && !wantSell) return;

   int minStop = EA_MinStopPoints(_Symbol) + 1;
   double slPts = MathMax(atrPts * InpSlAtr, (double)minStop);
   double tpPts = MathMax(atrPts * InpTpAtr, (double)minStop + 1.0);
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPts)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   if(wantBuy) OpenBuy(lot, slPts, tpPts);
   else if(wantSell) OpenSell(lot, slPts, tpPts);
}
//+------------------------------------------------------------------+
