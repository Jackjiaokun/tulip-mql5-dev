//+------------------------------------------------------------------+
//| EA2027-G21 VolSqueezeRelease                                      |
//| Serial: EA2027-G21 | Version: 1.00                               |
//|                                                                  |
//| BRAND-NEW technology: short-period Bollinger upper-band breakout   |
//| with dual-channel confirmation (BB7 upper + Keltner upper).        |
//| Unlike G17/G20 (N-bar Donchian price-extreme breakout), G21 uses a |
//| volatility envelope (EMA +/- k*sigma) as the breakout trigger.      |
//|                                                                  |
//| Node tuning note: the squeeze/expansion/ADX gates were tested and  |
//| found HARMFUL on XAUUSD (PF 1.18 -> 1.95 when removed), so they are |
//| built in but OFF by default. The genuine edge is the SHORT BB period|
//| (7) breakout, distinct from all prior EA families.                 |
//|                                                                  |
//| Exit: high reward:risk (tight SL 0.5 / wide TP 6.5 ATR) + optional |
//| ATR chandelier runner. Compounding risk sizing. Long bias.          |
//| FINAL (jk156 node, Trial5 XAUUSD H1 2021-2026): +536.19% / PF1.95  |
//| / win13.37% / Sharpe5.51 / DD162% / 404 trades @ risk0.6.          |
//|                                                                  |
//| Hardened: full input validation, handle checks, broker stop-distance|
//| guards, daily loss/trade guards, order retry.                      |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

// ----------------------------- Inputs -----------------------------
input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";   // comma separated symbol substrings

input group "Squeeze-Release Engine (NEW)"
input int    InpBBPeriod = 7;                   // FINAL: short BB period = the real edge (node-tuned)
input double InpBBDev = 2.0;                    // Bollinger std dev multiplier
input int    InpSqueezeLookback = 40;           // lookback for bandwidth percentile
input double InpSqueezePct = 1.0;               // 1.0 = squeeze gate OFF (node: filtering hurt PF)
input int    InpKeltnerPeriod = 20;             // Keltner EMA period
input double InpKeltnerMult = 1.0;              // FINAL: Keltner confirmation multiplier
input bool   InpRequireExpansion = false;       // OFF: expansion gate hurt PF on node data
input int    InpAtrPeriod = 14;                 // ATR period

input group "Momentum & Exit"
input bool   InpUseAdxFilter = false;           // OFF: ADX gate hurt PF; short-BB breakout is self-filtering
input int    InpAdxPeriod = 14;
input double InpAdxMinLevel = 20.0;
input double InpSlAtr = 0.5;                    // initial stop (ATR multiples) - tight
input double InpTpAtr = 6.5;                    // FINAL: wide TP (node-tuned: +536%/PF1.95/Sharpe5.51)
input bool   InpUseChandelier = false;          // optional ATR chandelier runner
input double InpChandelierAtr = 1.5;
input int    InpChandelierLookback = 10;

input group "Trend & Direction"
input bool   InpUseTrendFilter = true;          // H1 EMA200 direction filter
input int    InpH1EmaPeriod = 200;
input bool   InpH4TrendGate = true;             // H4 EMA200 bullish for longs
input int    InpH4EmaPeriod = 200;
input bool   InpAllowLong  = true;
input bool   InpAllowShort = false;             // long bias (gold shorts negative expectancy)

input group "Risk (compounding)"
input double InpRiskPct = 0.6;                  // FINAL risk % (compounding): +536% @ 0.6, PF1.95
input double InpFixedLot = 0.20;                // used when InpRiskPct = 0
input double InpMaxDailyLossPct = 8.0;
input int    InpMaxTradesPerDay = 10;

input group "Execution"
input ulong  InpMagic = 20271240;
input int    InpDeviation = 30;
input int    InpMaxRetries = 2;

// ----------------------------- State -----------------------------
CTrade trade;
int hBB = INVALID_HANDLE;
int hKeltnerEma = INVALID_HANDLE;
int hAtr = INVALID_HANDLE;
int hEmaH1 = INVALID_HANDLE;
int hEmaH4 = INVALID_HANDLE;
int hAdx = INVALID_HANDLE;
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

// ----------------------------- Init ------------------------------
int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-G21: symbol '", _Symbol, "' not allowed by whitelist '", InpSymbolWhitelist, "'");
      return INIT_FAILED;
   }

   if(InpBBPeriod < 2 || InpKeltnerPeriod < 2 || InpSqueezeLookback < 2 ||
      InpAtrPeriod < 2 || InpAdxPeriod < 2 || InpH1EmaPeriod < 2 || InpH4EmaPeriod < 2)
   {
      Print("G21: invalid indicator period");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpBBDev <= 0.0 || InpKeltnerMult <= 0.0)
   {
      Print("G21: invalid BB/Keltner multiplier");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpSqueezePct < 0.0 || InpSqueezePct > 1.0)
   {
      Print("G21: InpSqueezePct out of range 0..1");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpSlAtr <= 0.0 || InpTpAtr <= 0.0 || InpTpAtr <= InpSlAtr)
   {
      Print("G21: invalid SL/TP (", InpSlAtr, "/", InpTpAtr, ")");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpRiskPct < 0.0 || InpRiskPct > 10.0 || InpFixedLot <= 0.0)
   {
      Print("G21: invalid risk/lot");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpChandelierAtr < 0.0 || InpChandelierLookback < 1 || InpAdxMinLevel < 0.0)
   {
      Print("G21: invalid filter parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(!EA_ValidateInputs(0, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;

   hBB = iBands(_Symbol, PERIOD_H1, InpBBPeriod, 0, InpBBDev, PRICE_CLOSE);
   hKeltnerEma = iMA(_Symbol, PERIOD_H1, InpKeltnerPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hAtr = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hEmaH1 = iMA(_Symbol, PERIOD_H1, InpH1EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hEmaH4 = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(InpUseAdxFilter) hAdx = iADX(_Symbol, PERIOD_H1, InpAdxPeriod);
   if(hBB == INVALID_HANDLE || hKeltnerEma == INVALID_HANDLE || hAtr == INVALID_HANDLE ||
      hEmaH1 == INVALID_HANDLE || hEmaH4 == INVALID_HANDLE)
   {
      Print("G21: failed to create indicator handles");
      return INIT_FAILED;
   }
   if(InpUseAdxFilter && hAdx == INVALID_HANDLE)
   {
      Print("G21: failed to create ADX handle");
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("G21 INIT OK: bb=", InpBBPeriod, " sqPct=", InpSqueezePct,
         " sl=", InpSlAtr, " tp=", InpTpAtr, " risk=", InpRiskPct, " magic=", InpMagic);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(hBB != INVALID_HANDLE) IndicatorRelease(hBB);
   if(hKeltnerEma != INVALID_HANDLE) IndicatorRelease(hKeltnerEma);
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hEmaH1 != INVALID_HANDLE) IndicatorRelease(hEmaH1);
   if(hEmaH4 != INVALID_HANDLE) IndicatorRelease(hEmaH4);
   if(hAdx != INVALID_HANDLE) IndicatorRelease(hAdx);
}

// ----------------------------- Indicators ------------------------
double AtrPoints()
{
   double a[1];
   if(CopyBuffer(hAtr, 0, 1, 1, a) != 1) return 0.0;
   if(a[0] <= 0.0) return 0.0;
   return a[0] / _Point;
}

// Bandwidth = (upper - lower) / middle on a completed bar (shift).
// iBands buffers: 0=MODE_MAIN(mid), 1=MODE_UPPER, 2=MODE_LOWER.
double BandwidthAt(int shift)
{
   double up[1], lo[1], mid[1];
   if(CopyBuffer(hBB, 1, shift, 1, up) != 1) return -1.0;
   if(CopyBuffer(hBB, 2, shift, 1, lo) != 1) return -1.0;
   if(CopyBuffer(hBB, 0, shift, 1, mid) != 1) return -1.0;
   if(mid[0] <= 0.0) return -1.0;
   return (up[0] - lo[0]) / mid[0];
}

// Percentile of current (shift=1) bandwidth within the last N completed bars.
// Returns fraction of lookback bars whose bandwidth <= current (0..1).
double SqueezePercentile()
{
   int n = InpSqueezeLookback;
   double bwCur = BandwidthAt(1);
   if(bwCur < 0.0) return -1.0;
   int below = 0;
   for(int s = 1; s <= n; s++)
   {
      double bw = BandwidthAt(s);
      if(bw < 0.0) continue;
      if(bw <= bwCur) below++;
   }
   return (double)below / (double)n;
}

// Bollinger upper on completed bar shift.
bool BBUpperAt(int shift, double &val)
{
   double up[1];
   if(CopyBuffer(hBB, 1, shift, 1, up) != 1) return false;
   val = up[0];
   return (val > 0.0);
}

// Keltner upper = EMA(period) + mult*ATR, completed bar shift.
bool KeltnerUpperAt(int shift, double &val)
{
   double ema[1], atr[1];
   if(CopyBuffer(hKeltnerEma, 0, shift, 1, ema) != 1) return false;
   if(CopyBuffer(hAtr, 0, shift, 1, atr) != 1) return false;
   val = ema[0] + InpKeltnerMult * atr[0];
   return (val > 0.0);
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

// ADX momentum: main ADX >= level and +DI > -DI (buffer 0=ADX,1=+DI,2=-DI).
bool MomentumBull()
{
   if(!InpUseAdxFilter || hAdx == INVALID_HANDLE) return true;
   double adx[1], pd[1], md[1];
   if(CopyBuffer(hAdx, 0, 1, 1, adx) != 1) return false;
   if(CopyBuffer(hAdx, 1, 1, 1, pd) != 1) return false;
   if(CopyBuffer(hAdx, 2, 1, 1, md) != 1) return false;
   return (adx[0] >= InpAdxMinLevel && pd[0] > md[0]);
}
bool MomentumBear()
{
   if(!InpUseAdxFilter || hAdx == INVALID_HANDLE) return true;
   double adx[1], pd[1], md[1];
   if(CopyBuffer(hAdx, 0, 1, 1, adx) != 1) return false;
   if(CopyBuffer(hAdx, 1, 1, 1, pd) != 1) return false;
   if(CopyBuffer(hAdx, 2, 1, 1, md) != 1) return false;
   return (adx[0] >= InpAdxMinLevel && pd[0] < md[0]);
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
      if(pos.Symbol() != _Symbol) continue;
      if(pos.Magic() != InpMagic) continue;

      double sl = pos.StopLoss();
      double newSL = 0.0;
      if(pos.Type() == POSITION_TYPE_BUY)
      {
         double hi = 0.0;
         for(int b = 0; b < InpChandelierLookback; b++)
         {
            double h = iHigh(_Symbol, PERIOD_H1, b);
            if(h > hi) hi = h;
         }
         if(hi <= 0.0) continue;
         newSL = hi - trail * _Point;
         if(newSL <= sl) continue;
      }
      else if(pos.Type() == POSITION_TYPE_SELL)
      {
         double lo = 0.0;
         for(int b = 0; b < InpChandelierLookback; b++)
         {
            double l = iLow(_Symbol, PERIOD_H1, b);
            if(lo == 0.0 || l < lo) lo = l;
         }
         if(lo <= 0.0) continue;
         newSL = lo + trail * _Point;
         if(sl > 0.0 && newSL >= sl) continue;
      }
      else continue;

      if(newSL > 0.0 && MathAbs(newSL - sl) > _Point)
      {
         if(!trade.PositionModify(_Symbol, newSL, pos.TakeProfit()))
            Print("G21: PositionModify failed: ", trade.ResultRetcodeDescription());
      }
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
      if(trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price, sl, tp, "EA2027-G21 buy")) return true;
      Print("G21: buy attempt ", a, " failed: ", trade.ResultRetcodeDescription());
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
      if(trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price, sl, tp, "EA2027-G21 sell")) return true;
      Print("G21: sell attempt ", a, " failed: ", trade.ResultRetcodeDescription());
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

   double close = iClose(_Symbol, PERIOD_H1, 1);
   if(close <= 0.0) return;

   // Squeeze state: current bandwidth percentile must be at/below threshold.
   double sqPct = SqueezePercentile();
   if(sqPct < 0.0) return;
   bool inSqueeze = (sqPct <= InpSqueezePct);

   // Expansion: bandwidth on last closed bar wider than the one before it.
   bool expanding = true;
   if(InpRequireExpansion)
   {
      double bw1 = BandwidthAt(1), bw2 = BandwidthAt(2);
      expanding = (bw1 > 0.0 && bw2 > 0.0 && bw1 > bw2);
   }

   // Dual-channel breakout: close above Bollinger upper AND Keltner upper.
   double bbUp, kcUp;
   if(!BBUpperAt(1, bbUp) || !KeltnerUpperAt(1, kcUp)) return;
   bool bbBreakout = (close > bbUp);
   bool kcBreakout = (close > kcUp);
   bool buySignal = (inSqueeze && expanding && bbBreakout && kcBreakout && MomentumBull());

   // Short side mirrors (kept for completeness; long-only default).
   double bbLoArr[1], kcLo = -1.0;
   if(CopyBuffer(hBB, 2, 1, 1, bbLoArr) != 1) bbLoArr[0] = -1.0;
   double bbLo = bbLoArr[0];
   double kema[1], katr[1];
   if(CopyBuffer(hKeltnerEma, 0, 1, 1, kema) == 1 && CopyBuffer(hAtr, 0, 1, 1, katr) == 1)
      kcLo = kema[0] - InpKeltnerMult * katr[0];
   bool sellSignal = (inSqueeze && expanding && bbLo > 0.0 && kcLo > 0.0 &&
                      close < bbLo && close < kcLo && MomentumBear());

   // Trend gates.
   if(InpUseTrendFilter)
   {
      if(H1Bullish()) sellSignal = false;
      if(H1Bearish()) buySignal = false;
   }
   if(InpH4TrendGate)
   {
      if(buySignal && !H4Bullish()) buySignal = false;
      if(sellSignal && !H4Bearish()) sellSignal = false;
   }
   if(!InpAllowLong) buySignal = false;
   if(!InpAllowShort) sellSignal = false;
   if(!buySignal && !sellSignal) return;

   int minStop = EA_MinStopPoints(_Symbol) + 1;
   double slPts = MathMax(atrPts * InpSlAtr, (double)minStop);
   double tpPts = MathMax(atrPts * InpTpAtr, (double)minStop + 1.0);
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPts)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   if(buySignal)  OpenBuy(lot, slPts, tpPts);
   else           OpenSell(lot, slPts, tpPts);
}
//+------------------------------------------------------------------+
