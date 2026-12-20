//+------------------------------------------------------------------+
//| EA2027-G11 GoldDualStrategy                                       |
//| Serial: EA2027-G11 | Version: 1.00                               |
//| Two sub-strategies (trend breakout / range reversion) adaptive    |
//| via ADX, bidirectional, ATR risk engine.                          |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";   // comma separated symbol substrings, no spaces

input group "Regime Switch"
input bool   InpUseRegimeSwitch = true;         // true = ADX selects sub-strategy
input double InpAdxTrendLevel = 16.0;           // ADX >= level => trend (sub A), else range (sub B)
input int    InpAdxPeriod = 14;

input group "Sub A: Trend (Ichimoku + H4)"
input bool   InpEnableTrend = true;             // sub-strategy A enabled
input int    InpTenkan = 9;
input int    InpKijun  = 26;
input int    InpSenkou = 52;
input bool   InpH4Confluence = true;            // require H4 close beyond H4 EMA200
input bool   InpStrictH4Trend = false;          // also require H4 EMA slope (stricter, fewer trades)
input int    InpH4EmaPeriod = 200;
input double InpTrendSlAtr = 2.0;
input double InpTrendTpAtr = 6.0;
input double InpTrendTrailAtr = 3.0;            // chandelier for trend trades

input group "Sub B: Range (Bollinger + RSI)"
input bool   InpEnableRange = true;             // sub-strategy B enabled
input int    InpBollingerPeriod = 20;
input double InpBollingerDev = 2.0;
input int    InpRsiPeriod = 14;
input double InpRsiOversold = 30.0;
input double InpRsiOverbought = 70.0;
input double InpRangeSlAtr = 1.5;
input double InpRangeTpAtr = 2.0;               // fixed TP for range trades

input group "Risk"
input bool   InpAllowLong  = true;
input bool   InpAllowShort = true;              // bidirectional
input double InpRiskPct = 1.0;                  // 0 = use InpFixedLot
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 5.0;          // 0 = disabled
input int    InpMaxTradesPerDay = 10;           // 0 = disabled

input group "Management"
input int    InpChandelierLookback = 10;
input int    InpAtrPeriod = 14;
input ulong  InpMagic = 20271230;
input int    InpDeviation = 30;

CTrade trade;
int hIchi = INVALID_HANDLE;
int hAdx = INVALID_HANDLE;
int hBollinger = INVALID_HANDLE;
int hRsi = INVALID_HANDLE;
int hAtr = INVALID_HANDLE;
int hH4Ema = INVALID_HANDLE;
datetime lastBar = 0;

//+------------------------------------------------------------------+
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

//+------------------------------------------------------------------+
int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-G11 GoldDualStrategy: symbol '", _Symbol, "' not in whitelist '", InpSymbolWhitelist, "'");
      return INIT_FAILED;
   }
   if(!EA_ValidateInputs(0, InpTrendSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;
   if(InpAdxPeriod <= 0 || InpAtrPeriod <= 0 || InpChandelierLookback < 1 ||
      InpTenkan <= 0 || InpKijun <= 0 || InpSenkou <= 0 || InpH4EmaPeriod <= 0 ||
      InpBollingerPeriod <= 0 || InpRsiPeriod <= 0 ||
      InpTrendTpAtr <= InpTrendSlAtr || InpRangeTpAtr <= 0.0 || InpRangeSlAtr <= 0.0)
   {
      Print("Invalid ADX/ATR/Bollinger/RSI/risk parameters");
      return INIT_PARAMETERS_INCORRECT;
   }

   hIchi = iIchimoku(_Symbol, PERIOD_H1, InpTenkan, InpKijun, InpSenkou);
   hAdx = iADX(_Symbol, PERIOD_H1, InpAdxPeriod);
   hBollinger = iBands(_Symbol, PERIOD_H1, InpBollingerPeriod, 0, InpBollingerDev, PRICE_CLOSE);
   hRsi = iRSI(_Symbol, PERIOD_H1, InpRsiPeriod, PRICE_CLOSE);
   hAtr = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hH4Ema = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(hIchi == INVALID_HANDLE || hAdx == INVALID_HANDLE || hBollinger == INVALID_HANDLE ||
      hRsi == INVALID_HANDLE || hAtr == INVALID_HANDLE || hH4Ema == INVALID_HANDLE)
   {
      Print("Failed to create indicator handles");
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(hIchi != INVALID_HANDLE) IndicatorRelease(hIchi);
   if(hAdx != INVALID_HANDLE) IndicatorRelease(hAdx);
   if(hBollinger != INVALID_HANDLE) IndicatorRelease(hBollinger);
   if(hRsi != INVALID_HANDLE) IndicatorRelease(hRsi);
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hH4Ema != INVALID_HANDLE) IndicatorRelease(hH4Ema);
}

//+------------------------------------------------------------------+
double AtrPoints()
{
   double atr[1];
   if(CopyBuffer(hAtr, 0, 1, 1, atr) != 1) return 0.0;
   return atr[0] / _Point;
}

//+------------------------------------------------------------------+
double AdxValue()
{
   double adx[1];
   if(CopyBuffer(hAdx, 0, 1, 1, adx) != 1) return 0.0;
   return adx[0];
}

//+------------------------------------------------------------------+
bool CloudBounds(const int shift, double &top, double &bottom)
{
   double a[1], b[1];
   if(CopyBuffer(hIchi, 2, shift, 1, a) != 1) return false;
   if(CopyBuffer(hIchi, 3, shift, 1, b) != 1) return false;
   top    = MathMax(a[0], b[0]);
   bottom = MathMin(a[0], b[0]);
   return (top > bottom);
}

//+------------------------------------------------------------------+
bool H4Bull()
{
   double ema[2];
   if(CopyBuffer(hH4Ema, 0, 1, 2, ema) != 2) return false;
   if(InpStrictH4Trend)
      return (ema[0] > ema[1] && iClose(_Symbol, PERIOD_H4, 1) > ema[0]);
   return (iClose(_Symbol, PERIOD_H4, 1) > ema[0]);
}

//+------------------------------------------------------------------+
bool H4Bear()
{
   double ema[2];
   if(CopyBuffer(hH4Ema, 0, 1, 2, ema) != 2) return false;
   // Shorts always require a declining H4 EMA200 (avoid counter-trend sells in a bull market).
   return (ema[0] < ema[1] && iClose(_Symbol, PERIOD_H4, 1) < ema[0]);
}

//+------------------------------------------------------------------+
bool DailyGuardOK()
{
   double dayProfit = 0.0;
   int dayCount = 0;
   EA_DayStats(_Symbol, InpMagic, dayProfit, dayCount);

   if(InpMaxTradesPerDay > 0 && dayCount >= InpMaxTradesPerDay) return false;
   if(InpMaxDailyLossPct > 0.0)
   {
      double balance = AccountInfoDouble(ACCOUNT_BALANCE);
      if(dayProfit <= -balance * InpMaxDailyLossPct / 100.0) return false;
   }
   return true;
}

//+------------------------------------------------------------------+
// Trailing: chandelier for trend trades; for range trades, no trailing
// (fixed TP handles exit). Detect mode by comparing current SL distance.
void ManagePositions()
{
   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;
   double trendTrail = atrPts * InpTrendTrailAtr;

   CPositionInfo pos;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;

      // Only trail positions that have a TP near the trend target (trend trades).
      double tp = pos.TakeProfit();
      double price = pos.PriceOpen();
      double tpDist = (tp > 0.0) ? MathAbs(tp - price) / _Point : 0.0;
      double trendTpDist = atrPts * InpTrendTpAtr;
      if(MathAbs(tpDist - trendTpDist) > atrPts * 0.5) continue; // not a trend trade

      double newSL = 0.0;
      double sl = pos.StopLoss();

      if(pos.Type() == POSITION_TYPE_BUY)
      {
         double hi = 0.0;
         for(int b = 0; b < InpChandelierLookback; b++)
         {
            double h = iHigh(_Symbol, PERIOD_H1, b);
            if(hi == 0.0 || h > hi) hi = h;
         }
         newSL = hi - trendTrail * _Point;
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
         newSL = lo + trendTrail * _Point;
         if(sl > 0.0 && newSL >= sl) continue;
      }

      if(newSL > 0.0 && MathAbs(newSL - sl) > _Point)
      {
         if(!trade.PositionModify(_Symbol, newSL, pos.TakeProfit()))
            Print("PositionModify failed: ", trade.ResultRetcodeDescription());
      }
   }
}

//+------------------------------------------------------------------+
// Sub-strategy A: Ichimoku cloud breakout, bidirectional.
bool TrendSignal(bool &buy, bool &sell)
{
   buy = false;
   sell = false;
   if(!InpEnableTrend) return false;

   double top1, bottom1, top2, bottom2;
   if(!CloudBounds(1, top1, bottom1) || !CloudBounds(2, top2, bottom2)) return false;
   double close1 = iClose(_Symbol, PERIOD_H1, 1);
   double close2 = iClose(_Symbol, PERIOD_H1, 2);
   bool breakUp   = (close2 <= top2 && close1 > top1);
   bool breakDown = (close2 >= bottom2 && close1 < bottom1);
   double t[1], k[1];
   if(CopyBuffer(hIchi, 0, 1, 1, t) != 1 || CopyBuffer(hIchi, 1, 1, 1, k) != 1) return false;

   buy  = breakUp   && (t[0] > k[0]);
   sell = breakDown && (t[0] < k[0]);
   if(InpH4Confluence)
   {
      if(buy && !H4Bull()) buy = false;
      if(sell && !H4Bear()) sell = false;
   }
   return (buy || sell);
}

//+------------------------------------------------------------------+
// Sub-strategy B: Bollinger + RSI mean reversion, bidirectional.
bool RangeSignal(bool &buy, bool &sell)
{
   buy = false;
   sell = false;
   if(!InpEnableRange) return false;

   double upper[1], lower[1], middle[1], rsi[1];
   if(CopyBuffer(hBollinger, 1, 1, 1, upper)  != 1) return false; // 1=upper band
   if(CopyBuffer(hBollinger, 2, 1, 1, lower)  != 1) return false; // 2=lower band
   if(CopyBuffer(hBollinger, 0, 1, 1, middle) != 1) return false; // 0=middle
   if(CopyBuffer(hRsi, 0, 1, 1, rsi) != 1) return false;

   double close1 = iClose(_Symbol, PERIOD_H1, 1);
   double close2 = iClose(_Symbol, PERIOD_H1, 2);
   bool bullishCandle = (close1 > close2);
   bool bearishCandle = (close1 < close2);

   buy  = (close1 < lower[0] && rsi[0] < InpRsiOversold   && bullishCandle);
   sell = (close1 > upper[0] && rsi[0] > InpRsiOverbought && bearishCandle);
   // Conform mean-reversion trades to H4 direction too (counter-trend range trades are the main loser).
   if(InpH4Confluence)
   {
      if(buy && !H4Bull()) buy = false;
      if(sell && !H4Bear()) sell = false;
   }
   return (buy || sell);
}

//+------------------------------------------------------------------+
void OnTick()
{
   ManagePositions();

   if(!EA_IsNewBar(_Symbol, PERIOD_H1, lastBar)) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;
   if(!DailyGuardOK()) return;

   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;

   double adx = AdxValue();
   bool isTrend = (adx >= InpAdxTrendLevel);

   bool buy = false, sell = false;
   bool isTrendTrade = false;
   double slAtr = 0.0, tpAtr = 0.0;

   if(!InpUseRegimeSwitch)
   {
      // Both sub-strategies always active; trend takes priority.
      if(TrendSignal(buy, sell)) { isTrendTrade = true; slAtr = InpTrendSlAtr; tpAtr = InpTrendTpAtr; }
      else if(RangeSignal(buy, sell)) { isTrendTrade = false; slAtr = InpRangeSlAtr; tpAtr = InpRangeTpAtr; }
   }
   else if(isTrend)
   {
      if(TrendSignal(buy, sell)) { isTrendTrade = true; slAtr = InpTrendSlAtr; tpAtr = InpTrendTpAtr; }
   }
   else
   {
      if(RangeSignal(buy, sell)) { isTrendTrade = false; slAtr = InpRangeSlAtr; tpAtr = InpRangeTpAtr; }
   }

   if(InpAllowLong == false) buy = false;
   if(InpAllowShort == false) sell = false;
   if(!buy && !sell) return;

   double slPts = atrPts * slAtr;
   double tpPts = atrPts * tpAtr;
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPts)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   string tag = isTrendTrade ? "EA2027-G11 trend" : "EA2027-G11 range";
   if(buy)
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price,
                             price - slPts * _Point, price + tpPts * _Point, tag))
         Print("Buy failed: ", trade.ResultRetcodeDescription());
   }
   else
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price,
                             price + slPts * _Point, price - tpPts * _Point, tag))
         Print("Sell failed: ", trade.ResultRetcodeDescription());
   }
}
//+------------------------------------------------------------------+
