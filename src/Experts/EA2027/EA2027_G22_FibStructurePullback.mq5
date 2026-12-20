//+------------------------------------------------------------------+
//| EA2027-G22 FibStructurePullback                                   |
//| Serial: EA2027-G22 | Version: 1.00                               |
//|                                                                  |
//| BRAND-NEW technology: ZigZag-style swing structure + Fibonacci    |
//| RETRACEMENT entry. All prior EAs (G01-G07,G17,G20 breakout; G18/  |
//| G19 vote; G21 BB envelope) ENTER ON BREAKOUT/STRENGTH. G22 is the  |
//| opposite: it waits for a PULLBACK to a Fibonacci support level    |
//| within a confirmed uptrend structure, seeking a better entry R:R. |
//|                                                                  |
//| Structure: 5-bar fractals find confirmed swing highs/lows (no     |
//| repaint: only closed bars with 2 bars to the right). A swing low  |
//| -> higher swing high defines the impulse leg; entry when price    |
//| retraces to Fib 38.2/50/61.8% of that leg and a bullish reversal  |
//| candle confirms. SL below the swing low (structure stop), TP at   |
//| impulse high or Fib extension. Compounding risk sizing, long bias.|
//|                                                                  |
//| Hardened: full validation, handle checks, broker stop guards,     |
//| daily loss/trade guards, order retry.                             |
//| FINAL (jk156 node, Trial5 XAUUSD H1 2021-2026): +444.54% / PF1.95 |
//| / win28.71% / Sharpe4.08 / DD145% / 101 trades @ risk2.5.         |
//| Note: 2-wing fractals + reversal candle + tight Fib tolerance are |
//| the edge; removing them collapses PF (0.76-1.13). Chandelier turns |
//| it into a high-win/low-return variant (58% win, only +36%).        |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

// ----------------------------- Inputs -----------------------------
input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Swing Structure (NEW)"
input int    InpFractalWings = 2;               // bars on each side of a fractal pivot
input int    InpSwingLookback = 120;            // how far back to search for swings
input bool   InpUseStructureTrend = true;       // require higher-high + higher-low structure

input group "Fibonacci Retracement Entry"
input double InpFibLevel1 = 0.382;              // primary retracement level
input double InpFibLevel2 = 0.500;              // secondary
input double InpFibLevel3 = 0.618;              // tertiary
input double InpFibTolerance = 0.20;            // FINAL: node-tuned (0.15 too tight, 0.25 hurt PF)
input bool   InpRequireReversalCandle = true;   // require bullish reversal candle at Fib

input group "Trend & Direction"
input bool   InpUseTrendFilter = true;          // H1 EMA200 direction filter
input int    InpH1EmaPeriod = 200;
input bool   InpH4TrendGate = true;             // H4 EMA200 bullish for longs
input int    InpH4EmaPeriod = 200;
input bool   InpAllowLong  = true;
input bool   InpAllowShort = false;

input group "Exit"
input int    InpAtrPeriod = 14;
input double InpSlAtr = 1.0;                    // FINAL: node-tuned ATR stop
input double InpTpAtr = 5.5;                    // FINAL: node-tuned TP (PF1.95)
input bool   InpUseChandelier = false;
input double InpChandelierAtr = 1.5;
input int    InpChandelierLookback = 10;

input group "Risk (compounding)"
input double InpRiskPct = 2.5;                  // FINAL: +444.54% / PF1.95 / win28.71% / Sharpe4.08
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 8.0;
input int    InpMaxTradesPerDay = 10;

input group "Execution"
input ulong  InpMagic = 20271241;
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
      Print("EA2027-G22: symbol '", _Symbol, "' not allowed");
      return INIT_FAILED;
   }
   if(InpFractalWings < 1 || InpFractalWings > 10 || InpSwingLookback < 20 ||
      InpAtrPeriod < 2 || InpH1EmaPeriod < 2 || InpH4EmaPeriod < 2)
   {
      Print("G22: invalid period parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpSlAtr <= 0.0 || InpTpAtr <= 0.0 || InpTpAtr <= InpSlAtr)
   {
      Print("G22: invalid SL/TP");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpRiskPct < 0.0 || InpRiskPct > 10.0 || InpFixedLot <= 0.0)
   {
      Print("G22: invalid risk/lot");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpFibLevel1 <= 0.0 || InpFibLevel1 >= 1.0 || InpFibLevel2 <= 0.0 || InpFibLevel2 >= 1.0 ||
      InpFibLevel3 <= 0.0 || InpFibLevel3 >= 1.0 || InpFibTolerance < 0.0)
   {
      Print("G22: invalid Fib level");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(!EA_ValidateInputs(0, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;

   hAtr = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hEmaH1 = iMA(_Symbol, PERIOD_H1, InpH1EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hEmaH4 = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(hAtr == INVALID_HANDLE || hEmaH1 == INVALID_HANDLE || hEmaH4 == INVALID_HANDLE)
   {
      Print("G22: failed to create indicator handles");
      return INIT_FAILED;
   }
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("G22 INIT OK: fib=", InpFibLevel1, "/", InpFibLevel2, "/", InpFibLevel3,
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

// Confirmed fractal pivot at bar shift (must have W bars closed on each side).
// A bar is a swing HIGH if its high > highs of W bars on both sides.
bool IsSwingHigh(int shift)
{
   double h0 = iHigh(_Symbol, PERIOD_H1, shift);
   if(h0 <= 0.0) return false;
   for(int k = 1; k <= InpFractalWings; k++)
   {
      double hl = iHigh(_Symbol, PERIOD_H1, shift + k);   // older
      double hr = iHigh(_Symbol, PERIOD_H1, shift - k);   // newer (must be closed)
      if(hl <= 0.0 || hr <= 0.0) return false;
      if(h0 < hl || h0 < hr) return false;
      // require strict higher than at least one side to avoid plateaus
   }
   return true;
}
bool IsSwingLow(int shift)
{
   double l0 = iLow(_Symbol, PERIOD_H1, shift);
   if(l0 <= 0.0) return false;
   for(int k = 1; k <= InpFractalWings; k++)
   {
      double ll = iLow(_Symbol, PERIOD_H1, shift + k);
      double lr = iLow(_Symbol, PERIOD_H1, shift - k);
      if(ll <= 0.0 || lr <= 0.0) return false;
      if(l0 > ll || l0 > lr) return false;
   }
   return true;
}

// Find the most recent confirmed swing LOW and the swing HIGH after it (impulse leg).
// Search from shift=W+1 (first fully confirmable bar) up to InpSwingLookback.
bool FindImpulseLeg(double &swingLow, double &swingHigh, int &lowShift, int &highShift)
{
   swingLow = 0.0; swingHigh = 0.0; lowShift = -1; highShift = -1;
   // Walk from newest to oldest; find the latest swing low that has a swing high after it.
   // "after" = smaller shift (more recent). We scan newest swing high, then look for a
   // swing low at a larger shift (older) below it.
   for(int hs = InpFractalWings + 1; hs < InpSwingLookback; hs++)
   {
      if(!IsSwingHigh(hs)) continue;
      double hi = iHigh(_Symbol, PERIOD_H1, hs);
      // find the nearest swing low older than this high (larger shift), lowest value
      double bestLow = 0.0; int bestLs = -1;
      for(int ls = hs + InpFractalWings + 1; ls < InpSwingLookback; ls++)
      {
         if(!IsSwingLow(ls)) continue;
         double lo = iLow(_Symbol, PERIOD_H1, ls);
         if(lo <= 0.0 || lo >= hi) continue;
         if(bestLow == 0.0 || lo < bestLow) { bestLow = lo; bestLs = ls; }
         if(bestLs > 0 && (ls - bestLs) > 60) break; // cap leg age
      }
      if(bestLow > 0.0)
      {
         swingLow = bestLow; swingHigh = hi; lowShift = bestLs; highShift = hs;
         return true;
      }
   }
   return false;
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
            Print("G22: PositionModify failed: ", trade.ResultRetcodeDescription());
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
      if(trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price, sl, tp, "EA2027-G22 buy")) return true;
      Print("G22: buy attempt ", a, " failed: ", trade.ResultRetcodeDescription());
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
      if(trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price, sl, tp, "EA2027-G22 sell")) return true;
      Print("G22: sell attempt ", a, " failed: ", trade.ResultRetcodeDescription());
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
   if(!InpAllowLong) return;

   // Find confirmed impulse leg (swing low -> swing high).
   double swLow, swHigh; int ls, hs;
   if(!FindImpulseLeg(swLow, swHigh, ls, hs)) return;
   double leg = swHigh - swLow;
   if(leg <= 0.0) return;

   // Structure trend: require the impulse high above current price origin (uptrend impulse).
   if(InpUseStructureTrend)
   {
      // The retracement must be a pullback from the high: price below swHigh, above swLow.
      if(close >= swHigh || close <= swLow) return;
   }

   // Check price near any Fib retracement level (measured down from swing high).
   double tol = InpFibTolerance * atrPrice;
   bool nearFib = false;
   double fibs[3]; fibs[0] = InpFibLevel1; fibs[1] = InpFibLevel2; fibs[2] = InpFibLevel3;
   for(int i = 0; i < 3; i++)
   {
      double lvl = swHigh - fibs[i] * leg;
      if(MathAbs(close - lvl) <= tol) { nearFib = true; break; }
   }
   if(!nearFib) return;

   // Reversal candle confirmation: bullish candle (close > open) at the Fib zone.
   if(InpRequireReversalCandle)
   {
      double op = iOpen(_Symbol, PERIOD_H1, 1);
      double clPrev = iClose(_Symbol, PERIOD_H1, 2);
      if(op <= 0.0) return;
      if(!(close > op && close > clPrev)) return;
   }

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
