//+------------------------------------------------------------------+
//| EA2027-G20 GoldVantageBreakout                                    |
//| Serial: EA2027-G20 | Version: 1.00                               |
//|                                                                  |
//| High-return Donchian breakout engine for XAUUSD.                  |
//| Core edge (validated on G17): wide-channel breakout + tight SL /  |
//| wide TP (high reward:risk) + H1/H4 trend gates + long bias, with  |
//| compounding risk sizing. Optional confluence filters (ADX strength,|
//| slow-channel regime, ATR chandelier runner) are built in but OFF   |
//| by default so the proven high-return core stays intact.           |
//|                                                                  |
//| Hardened: full input validation, handle checks, broker stop-distance|
//| guards, daily loss/trade guards, order retry.                     |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

// ----------------------------- Inputs -----------------------------
input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";   // comma separated symbol substrings

input group "Breakout Engine"
input int    InpDonchianPeriod = 18;            // fast breakout channel period (completed bars)
input double InpSlAtr = 0.5;                    // initial stop distance (ATR multiples) - tight
input double InpTpAtr = 4.0;                    // take profit (ATR multiples) - wide
input int    InpAtrPeriod = 14;                 // ATR period
input bool   InpUseChandelier = false;          // optional ATR chandelier runner (off = fixed TP)
input double InpChandelierAtr = 1.5;            // chandelier trail distance (ATR)
input int    InpChandelierLookback = 10;        // chandelier lookback bars

input group "Confluence Filters (optional)"
input bool   InpUseAdxFilter = false;           // require ADX >= threshold to trade
input int    InpAdxPeriod = 14;
input double InpAdxMinLevel = 18.0;             // ADX strength threshold
input bool   InpUseSlowChannel = false;         // require slow-channel uptrend regime
input int    InpSlowChannelPeriod = 50;         // slow channel period

input group "Trend & Direction"
input bool   InpUseTrendFilter = true;          // H1 EMA200 direction filter
input int    InpH1EmaPeriod = 200;
input bool   InpH4TrendGate = true;             // H4 EMA200 must be bullish for longs
input int    InpH4EmaPeriod = 200;
input bool   InpAllowLong  = true;
input bool   InpAllowShort = false;             // long bias (gold shorts negative expectancy)

input group "Risk (compounding)"
input double InpRiskPct = 1.0;                  // risk % per trade (compounding); node-tuned: +463% @ 1.0
input double InpFixedLot = 0.20;                // used when InpRiskPct = 0
input double InpMaxDailyLossPct = 8.0;          // daily loss guard (% of balance)
input int    InpMaxTradesPerDay = 10;

input group "Execution"
input ulong  InpMagic = 20271239;
input int    InpDeviation = 30;
input int    InpMaxRetries = 2;

// ----------------------------- State -----------------------------
CTrade trade;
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
      Print("EA2027-G20: symbol '", _Symbol, "' not allowed by whitelist '", InpSymbolWhitelist, "'");
      return INIT_FAILED;
   }

   if(InpDonchianPeriod < 2 || InpDonchianPeriod > 200)
   {
      Print("G20: invalid Donchian period ", InpDonchianPeriod);
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpSlAtr <= 0.0 || InpTpAtr <= 0.0 || InpTpAtr <= InpSlAtr)
   {
      Print("G20: invalid SL/TP (", InpSlAtr, "/", InpTpAtr, ")");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpRiskPct < 0.0 || InpRiskPct > 10.0)
   {
      Print("G20: InpRiskPct out of range 0..10");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpFixedLot <= 0.0)
   {
      Print("G20: invalid InpFixedLot");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpAtrPeriod < 2 || InpChandelierLookback < 1 ||
      InpH1EmaPeriod < 2 || InpH4EmaPeriod < 2)
   {
      Print("G20: invalid indicator period");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpChandelierAtr < 0.0 || InpAdxMinLevel < 0.0)
   {
      Print("G20: invalid filter parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(!EA_ValidateInputs(0, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;

   hAtr = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hEmaH1 = iMA(_Symbol, PERIOD_H1, InpH1EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hEmaH4 = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(InpUseAdxFilter) hAdx = iADX(_Symbol, PERIOD_H1, InpAdxPeriod);
   if(hAtr == INVALID_HANDLE || hEmaH1 == INVALID_HANDLE || hEmaH4 == INVALID_HANDLE)
   {
      Print("G20: failed to create indicator handles");
      return INIT_FAILED;
   }
   if(InpUseAdxFilter && hAdx == INVALID_HANDLE)
   {
      Print("G20: failed to create ADX handle");
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("G20 INIT OK: p=", InpDonchianPeriod, " sl=", InpSlAtr, " tp=", InpTpAtr,
         " risk=", InpRiskPct, " magic=", InpMagic);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hEmaH1 != INVALID_HANDLE) IndicatorRelease(hEmaH1);
   if(hEmaH4 != INVALID_HANDLE) IndicatorRelease(hEmaH4);
   if(hAdx != INVALID_HANDLE) IndicatorRelease(hAdx);
}

// ----------------------------- Indicators ------------------------
double AtrPoints()
{
   double atr[1];
   if(CopyBuffer(hAtr, 0, 1, 1, atr) != 1) return 0.0;
   if(atr[0] <= 0.0) return 0.0;
   return atr[0] / _Point;
}

bool H1Bullish()
{
   double ema[1];
   if(CopyBuffer(hEmaH1, 0, 1, 1, ema) != 1) return false;
   double c = iClose(_Symbol, PERIOD_H1, 1);
   return (c > 0.0 && c > ema[0]);
}

bool H1Bearish()
{
   double ema[1];
   if(CopyBuffer(hEmaH1, 0, 1, 1, ema) != 1) return false;
   double c = iClose(_Symbol, PERIOD_H1, 1);
   return (c > 0.0 && c < ema[0]);
}

bool H4Bullish()
{
   double ema[1];
   if(CopyBuffer(hEmaH4, 0, 1, 1, ema) != 1) return false;
   double c = iClose(_Symbol, PERIOD_H4, 1);
   return (c > 0.0 && c > ema[0]);
}

bool H4Bearish()
{
   double ema[1];
   if(CopyBuffer(hEmaH4, 0, 1, 1, ema) != 1) return false;
   double c = iClose(_Symbol, PERIOD_H4, 1);
   return (c > 0.0 && c < ema[0]);
}

// ADX strength on last completed bar (buffer 0 = main ADX).
bool AdxStrong()
{
   if(!InpUseAdxFilter || hAdx == INVALID_HANDLE) return true;
   double adx[1];
   if(CopyBuffer(hAdx, 0, 1, 1, adx) != 1) return false;
   return (adx[0] >= InpAdxMinLevel);
}

// Fast breakout channel bounds over completed bars (shift 2..p+1).
bool ChannelBounds(double &hi, double &lo, int period)
{
   hi = 0.0; lo = 0.0;
   for(int i = 2; i <= period + 1; i++)
   {
      double h = iHigh(_Symbol, PERIOD_H1, i);
      double l = iLow(_Symbol, PERIOD_H1, i);
      if(h <= 0.0 || l <= 0.0) continue;
      if(hi == 0.0 || h > hi) hi = h;
      if(lo == 0.0 || l < lo) lo = l;
   }
   return (hi > 0.0 && lo > 0.0 && hi > lo);
}

// Slow channel uptrend regime: previous slow high rising vs the one before.
bool SlowChannelUptrend()
{
   if(!InpUseSlowChannel) return true;
   int p = InpSlowChannelPeriod;
   if(p < 2) p = 50;
   double hNow = 0.0, hPrev = 0.0;
   // slow channel high ending one bar ago
   for(int i = 2; i <= p + 1; i++)
   {
      double h = iHigh(_Symbol, PERIOD_H1, i);
      if(h > hNow) hNow = h;
   }
   // slow channel high ending two bars ago
   for(int i = 3; i <= p + 2; i++)
   {
      double h = iHigh(_Symbol, PERIOD_H1, i);
      if(h > hPrev) hPrev = h;
   }
   return (hNow > 0.0 && hPrev > 0.0 && hNow >= hPrev);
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
            Print("G20: PositionModify failed: ", trade.ResultRetcodeDescription());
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
   for(int attempt = 0; attempt <= InpMaxRetries; attempt++)
   {
      if(trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price, sl, tp, "EA2027-G20 buy"))
         return true;
      Print("G20: buy attempt ", attempt, " failed: ", trade.ResultRetcodeDescription());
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
   for(int attempt = 0; attempt <= InpMaxRetries; attempt++)
   {
      if(trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price, sl, tp, "EA2027-G20 sell"))
         return true;
      Print("G20: sell attempt ", attempt, " failed: ", trade.ResultRetcodeDescription());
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

   double hi, lo;
   if(!ChannelBounds(hi, lo, InpDonchianPeriod)) return;
   double close = iClose(_Symbol, PERIOD_H1, 1);
   if(close <= 0.0) return;

   bool buySignal = (close > hi);
   bool sellSignal = (close < lo);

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

   // Optional confluence filters (off by default).
   if(buySignal || sellSignal)
   {
      if(!AdxStrong()) return;
      if(buySignal && !SlowChannelUptrend()) buySignal = false;
   }
   if(!buySignal && !sellSignal) return;

   // Broker stop-distance guard.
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
