//+------------------------------------------------------------------+
//| EA2027-G02 GoldSessionBreakout                                    |
//| Serial: EA2027-G02 | Version: 1.00                               |
//| Asian range breakout with trend filter and ATR risk engine.       |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";   // comma separated symbol substrings, no spaces

input group "Asian Range"
input int    InpAsiaStart = 0;                  // broker time, inclusive
input int    InpAsiaEnd   = 7;                  // broker time, exclusive
input int    InpBreakoutStart = 7;              // broker time, inclusive
input int    InpBreakoutEnd   = 20;             // broker time, exclusive
input int    InpBreakoutBufferPoints = 30;      // buffer beyond range high/low
input int    InpMinRangePoints = 200;           // skip too narrow ranges

input group "Filters"
input bool   InpUseTrendFilter = true;          // H1 EMA200 direction
input int    InpMinAtrPoints = 50;              // minimum M15 ATR volatility
input int    InpMaxSpreadPoints = 250;

input group "Risk"
input double InpSlAtr = 2.0;
input double InpTpAtr = 4.0;
input double InpRiskPct = 0.5;                  // 0 = use InpFixedLot
input double InpFixedLot = 0.10;
input double InpMaxDailyLossPct = 3.0;          // 0 = disabled
input int    InpMaxTradesPerDay = 2;            // 0 = disabled

input group "Management"
input ulong  InpMagic = 20271221;
input int    InpDeviation = 30;
input bool   InpUseBE = true;
input double InpBEStartATR = 1.0;
input int    InpBEBufferPoints = 20;
input bool   InpUseTrailing = true;
input double InpTrailATR = 2.0;
input double InpTrailStepATR = 0.5;

CTrade trade;
int hAtr      = INVALID_HANDLE;
int hH1Ema200 = INVALID_HANDLE;
datetime lastBar = 0;

double asianHigh = 0.0;
double asianLow  = 0.0;
datetime rangeDay = 0;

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
      Print("EA2027-G02 GoldSessionBreakout: symbol '", _Symbol, "' not in whitelist '", InpSymbolWhitelist, "'");
      return INIT_FAILED;
   }
   if(!EA_ValidateInputs(InpMaxSpreadPoints, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;
   if(InpAsiaStart < 0 || InpAsiaStart > 23 || InpAsiaEnd < 1 || InpAsiaEnd > 24 ||
      InpBreakoutStart < 0 || InpBreakoutStart > 23 || InpBreakoutEnd < 1 || InpBreakoutEnd > 24)
   {
      Print("Invalid session hours");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpAsiaEnd <= InpAsiaStart || InpBreakoutEnd <= InpBreakoutStart)
   {
      Print("Session end must be greater than start");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpMinAtrPoints < 0 || InpMinRangePoints < 0)
   {
      Print("Invalid ATR/range thresholds");
      return INIT_PARAMETERS_INCORRECT;
   }

   hAtr = iATR(_Symbol, PERIOD_M15, 14);
   hH1Ema200 = iMA(_Symbol, PERIOD_H1, 200, 0, MODE_EMA, PRICE_CLOSE);
   if(hAtr == INVALID_HANDLE || hH1Ema200 == INVALID_HANDLE)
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
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hH1Ema200 != INVALID_HANDLE) IndicatorRelease(hH1Ema200);
}

//+------------------------------------------------------------------+
double CurrentAtrPoints()
{
   double atr[1];
   if(CopyBuffer(hAtr, 0, 1, 1, atr) != 1) return 0.0;
   return atr[0] / _Point;
}

//+------------------------------------------------------------------+
// Compute the Asian session high/low once per broker day.
void UpdateAsianRange()
{
   MqlDateTime tm;
   TimeToStruct(iTime(_Symbol, PERIOD_M15, 0), tm);
   datetime dayStart = StringToTime(TimeToString(iTime(_Symbol, PERIOD_M15, 0), TIME_DATE));
   if(tm.hour < InpAsiaEnd) return;
   if(rangeDay == dayStart) return;

   datetime start = dayStart + InpAsiaStart * 3600;
   datetime end   = dayStart + InpAsiaEnd * 3600;
   double hi = 0.0;
   double lo = 0.0;
   int bars = (InpAsiaEnd - InpAsiaStart) * 4 + 4;

   for(int i = 0; i < bars; i++)
   {
      datetime bt = iTime(_Symbol, PERIOD_M15, i);
      if(bt < start) break;
      if(bt >= end) continue;
      double h = iHigh(_Symbol, PERIOD_M15, i);
      double l = iLow(_Symbol, PERIOD_M15, i);
      if(hi == 0.0 || h > hi) hi = h;
      if(lo == 0.0 || l < lo) lo = l;
   }

   if(hi > 0.0 && lo > 0.0 && hi > lo)
   {
      asianHigh = hi;
      asianLow  = lo;
      rangeDay  = dayStart;
   }
}

//+------------------------------------------------------------------+
int TrendDirection()
{
   double ema[1];
   if(CopyBuffer(hH1Ema200, 0, 1, 1, ema) != 1) return 0;
   double close = iClose(_Symbol, PERIOD_H1, 1);
   if(close > ema[0]) return 1;
   if(close < ema[0]) return -1;
   return 0;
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
   double atrPts = CurrentAtrPoints();
   if(atrPts <= 0.0) return;

   CPositionInfo pos;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;

      double entry = pos.PriceOpen();
      double sl    = pos.StopLoss();
      double tp    = pos.TakeProfit();
      double newSL = sl;

      if(pos.Type() == POSITION_TYPE_BUY)
      {
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double fav = (bid - entry) / _Point;
         if(InpUseBE && (sl == 0.0 || sl < entry) && fav >= atrPts * InpBEStartATR)
            newSL = entry + InpBEBufferPoints * _Point;
         if(InpUseTrailing)
         {
            double trail = bid - atrPts * InpTrailATR * _Point;
            double step  = atrPts * InpTrailStepATR * _Point;
            if(trail > newSL + step) newSL = trail;
         }
      }
      else if(pos.Type() == POSITION_TYPE_SELL)
      {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double fav = (entry - ask) / _Point;
         if(InpUseBE && (sl == 0.0 || sl > entry) && fav >= atrPts * InpBEStartATR)
            newSL = entry - InpBEBufferPoints * _Point;
         if(InpUseTrailing)
         {
            double trail = ask + atrPts * InpTrailATR * _Point;
            double step  = atrPts * InpTrailStepATR * _Point;
            if(newSL == 0.0 || trail < newSL - step) newSL = trail;
         }
      }

      if(newSL > 0.0 && MathAbs(newSL - sl) > _Point)
      {
         if(!trade.PositionModify(_Symbol, newSL, tp))
            Print("PositionModify failed: ", trade.ResultRetcodeDescription());
      }
   }
}

//+------------------------------------------------------------------+
void OnTick()
{
   ManagePositions();

   if(!EA_IsNewBar(_Symbol, PERIOD_M15, lastBar)) return;
   if(EA_SpreadPoints(_Symbol) > InpMaxSpreadPoints) return;
   UpdateAsianRange();

   if(!EA_IsSessionActive(InpBreakoutStart, InpBreakoutEnd)) return;
   if(rangeDay == 0) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;
   if(!DailyGuardOK()) return;

   double rangePts = (asianHigh - asianLow) / _Point;
   if(rangePts < InpMinRangePoints) return;

   double atrPts = CurrentAtrPoints();
   if(atrPts < InpMinAtrPoints) return;

   double slPts = atrPts * InpSlAtr;
   double tpPts = atrPts * InpTpAtr;
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double close = iClose(_Symbol, PERIOD_M15, 1);
   double prev  = iClose(_Symbol, PERIOD_M15, 2);
   double buffer = InpBreakoutBufferPoints * _Point;
   int trend = TrendDirection();

   bool buySignal  = (close > asianHigh + buffer && prev <= asianHigh + buffer);
   bool sellSignal = (close < asianLow  - buffer && prev >= asianLow  - buffer);

   if(InpUseTrendFilter)
   {
      if(trend > 0) sellSignal = false;
      if(trend < 0) buySignal  = false;
   }
   if(!buySignal && !sellSignal) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPts)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   if(buySignal)
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price,
                             price - slPts * _Point, price + tpPts * _Point, "EA2027-G02 buy"))
         Print("Buy failed: ", trade.ResultRetcodeDescription());
   }
   else
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price,
                             price + slPts * _Point, price - tpPts * _Point, "EA2027-G02 sell"))
         Print("Sell failed: ", trade.ResultRetcodeDescription());
   }
}
