//+------------------------------------------------------------------+
//| EA2027-G10 GoldMTFConfluence                                      |
//| Serial: EA2027-G10 | Version: 1.00                               |
//| H4 trend confluence + H1 breakout, long bias, ATR chandelier.     |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";   // comma separated symbol substrings, no spaces

input group "Signal (H1)"
input int    InpSignalMode = 0;                 // 0 = Ichimoku cloud breakout (final), 1 = Donchian
input int    InpDonchianPeriod = 15;            // used when SignalMode=1
input int    InpTenkan = 9;                     // Ichimoku tenkan-sen
input int    InpKijun  = 26;                    // Ichimoku kijun-sen
input int    InpSenkou = 52;                    // Ichimoku senkou span B
input bool   InpUseTrendFilter = true;          // H1 EMA200 direction
input int    InpAtrPeriod = 14;
input double InpSlAtr = 2.0;
input double InpTpAtr = 6.0;

input group "H4 Confluence"
input bool   InpH4Confluence = true;            // require H4 EMA200 uptrend for longs
input int    InpH4EmaPeriod = 200;              // H4 EMA period for direction

input group "Risk"
input bool   InpAllowSell = false;              // false = long only (gold long bias)
input double InpRiskPct = 1.0;                  // 0 = use InpFixedLot
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 5.0;          // 0 = disabled
input int    InpMaxTradesPerDay = 10;           // 0 = disabled

input group "Management"
input double InpChandelierAtr = 3.0;            // trailing distance in ATR
input int    InpChandelierLookback = 10;        // bars used for highest/lowest
input ulong  InpMagic = 20271229;
input int    InpDeviation = 30;

CTrade trade;
int hIchi = INVALID_HANDLE;
int hAtr = INVALID_HANDLE;
int hEma200 = INVALID_HANDLE;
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
      Print("EA2027-G10 GoldMTFConfluence: symbol '", _Symbol, "' not in whitelist '", InpSymbolWhitelist, "'");
      return INIT_FAILED;
   }
   if(!EA_ValidateInputs(0, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;
   if(InpSignalMode < 0 || InpSignalMode > 1 || InpAtrPeriod <= 0 || InpTpAtr <= InpSlAtr ||
      InpChandelierAtr <= 0.0 || InpChandelierLookback < 1 || InpH4EmaPeriod <= 0 ||
      InpDonchianPeriod < 2 || InpTenkan <= 0 || InpKijun <= 0 || InpSenkou <= 0)
   {
      Print("Invalid signal/confluence/risk parameters");
      return INIT_PARAMETERS_INCORRECT;
   }

   hAtr = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hEma200 = iMA(_Symbol, PERIOD_H1, 200, 0, MODE_EMA, PRICE_CLOSE);
   hH4Ema = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(InpSignalMode == 0)
      hIchi = iIchimoku(_Symbol, PERIOD_H1, InpTenkan, InpKijun, InpSenkou);
   if(hAtr == INVALID_HANDLE || hEma200 == INVALID_HANDLE || hH4Ema == INVALID_HANDLE ||
      (InpSignalMode == 0 && hIchi == INVALID_HANDLE))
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
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hEma200 != INVALID_HANDLE) IndicatorRelease(hEma200);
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
int TrendDirection()
{
   double ema[1];
   if(CopyBuffer(hEma200, 0, 1, 1, ema) != 1) return 0;
   double close = iClose(_Symbol, PERIOD_H1, 1);
   if(close > ema[0]) return 1;
   if(close < ema[0]) return -1;
   return 0;
}

//+------------------------------------------------------------------+
// H4 EMA200 must be rising (ema[1] > ema[2]) and H4 close above it.
bool H4BullConfluence()
{
   double ema[1];
   if(CopyBuffer(hH4Ema, 0, 1, 1, ema) != 1) return false;
   double close = iClose(_Symbol, PERIOD_H4, 1);
   return (close > ema[0]);
}

//+------------------------------------------------------------------+
bool H4BearConfluence()
{
   double ema[1];
   if(CopyBuffer(hH4Ema, 0, 1, 1, ema) != 1) return false;
   double close = iClose(_Symbol, PERIOD_H4, 1);
   return (close < ema[0]);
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
double ChannelHigh()
{
   double hi = 0.0;
   for(int i = 2; i <= InpDonchianPeriod + 1; i++)
   {
      double h = iHigh(_Symbol, PERIOD_H1, i);
      if(hi == 0.0 || h > hi) hi = h;
   }
   return hi;
}

//+------------------------------------------------------------------+
double ChannelLow()
{
   double lo = 0.0;
   for(int i = 2; i <= InpDonchianPeriod + 1; i++)
   {
      double l = iLow(_Symbol, PERIOD_H1, i);
      if(lo == 0.0 || l < lo) lo = l;
   }
   return lo;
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
void ManagePositions()
{
   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;
   double trailPoints = atrPts * InpChandelierAtr;

   CPositionInfo pos;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;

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
         newSL = hi - trailPoints * _Point;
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
         newSL = lo + trailPoints * _Point;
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
void OnTick()
{
   ManagePositions();

   if(!EA_IsNewBar(_Symbol, PERIOD_H1, lastBar)) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;
   if(!DailyGuardOK()) return;

   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;

   double close1 = iClose(_Symbol, PERIOD_H1, 1);
   bool buySignal = false, sellSignal = false;

   if(InpSignalMode == 0)
   {
      // Ichimoku cloud breakout
      double top1, bottom1, top2, bottom2;
      if(!CloudBounds(1, top1, bottom1) || !CloudBounds(2, top2, bottom2)) return;
      double close2 = iClose(_Symbol, PERIOD_H1, 2);
      bool breakUp   = (close2 <= top2 && close1 > top1);
      bool breakDown = (close2 >= bottom2 && close1 < bottom1);
      double t[1], k[1];
      if(CopyBuffer(hIchi, 0, 1, 1, t) != 1 || CopyBuffer(hIchi, 1, 1, 1, k) != 1) return;
      buySignal  = breakUp   && (t[0] > k[0]);
      sellSignal = breakDown && (t[0] < k[0]);
   }
   else
   {
      // Donchian breakout
      double hi = ChannelHigh();
      double lo = ChannelLow();
      if(hi <= 0.0 || lo <= 0.0 || hi <= lo) return;
      buySignal  = (close1 > hi);
      sellSignal = (close1 < lo);
   }

   if(InpUseTrendFilter)
   {
      int trend = TrendDirection();
      if(trend > 0) sellSignal = false;
      if(trend < 0) buySignal  = false;
   }
   if(InpH4Confluence)
   {
      if(buySignal && !H4BullConfluence()) buySignal = false;
      if(sellSignal && !H4BearConfluence()) sellSignal = false;
   }
   if(!InpAllowSell) sellSignal = false;
   if(!buySignal && !sellSignal) return;

   double slPts = atrPts * InpSlAtr;
   double tpPts = atrPts * InpTpAtr;
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPts)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   if(buySignal)
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price,
                             price - slPts * _Point, price + tpPts * _Point, "EA2027-G10 buy"))
         Print("Buy failed: ", trade.ResultRetcodeDescription());
   }
   else
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price,
                             price + slPts * _Point, price - tpPts * _Point, "EA2027-G10 sell"))
         Print("Sell failed: ", trade.ResultRetcodeDescription());
   }
}
//+------------------------------------------------------------------+
