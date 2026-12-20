//+------------------------------------------------------------------+
//| EA2027-G05 GoldTrendPro                                           |
//| Serial: EA2027-G05 | Version: 1.00                               |
//| H1 trend + M15 pullback, no spread cap, aggressive sizing.        |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";   // comma separated symbol substrings, no spaces
input bool   InpUseSession      = true;
input int    InpStartHour       = 7;             // broker time, inclusive
input int    InpEndHour         = 21;            // broker time, exclusive

input group "Trend (H1)"
input ENUM_TIMEFRAMES InpTrendTF = PERIOD_H1;
input int             InpTrendFast = 50;
input int             InpTrendSlow = 200;
input int             InpAdxPeriod = 14;
input double          InpMinADX = 20.0;          // minimum trend strength

input group "Entry (M15)"
input ENUM_TIMEFRAMES InpEntryTF = PERIOD_M15;
input int             InpEntryEma = 20;
input int             InpPullbackPoints = 50;    // how deep the pullback may reach
input int             InpAtrPeriod = 14;
input double          InpSlAtr = 2.0;            // stop loss in ATR multiples
input double          InpTpAtr = 4.0;            // take profit in ATR multiples

input group "Risk"
input double InpRiskPct        = 1.0;            // 0 = use InpFixedLot
input double InpFixedLot       = 0.20;
input int    InpMaxSpreadPoints = 0;             // 0 = NO spread cap
input double InpMaxDailyLossPct = 5.0;           // 0 = disabled
input int    InpMaxTradesPerDay = 10;            // 0 = disabled

input group "Management"
input ulong  InpMagic          = 20271224;
input int    InpDeviation      = 30;
input bool   InpUseBE          = true;
input double InpBEStartATR     = 1.0;            // move to BE after this much ATR in favor
input int    InpBEBufferPoints = 20;
input bool   InpUseTrailing    = true;
input double InpTrailATR       = 2.0;            // ATR distance for trailing stop
input double InpTrailStepATR   = 0.5;            // minimum ATR improvement before adjusting

CTrade trade;
int hTrendFast = INVALID_HANDLE;
int hTrendSlow = INVALID_HANDLE;
int hAdx       = INVALID_HANDLE;
int hEntryEma  = INVALID_HANDLE;
int hAtr       = INVALID_HANDLE;
datetime lastEntryBar = 0;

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
      Print("EA2027-G05 GoldTrendPro: symbol '", _Symbol, "' not in whitelist '", InpSymbolWhitelist, "'");
      return INIT_FAILED;
   }
   if(!EA_ValidateInputs(InpMaxSpreadPoints, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;
   if(InpTrendFast <= 0 || InpTrendSlow <= 0 || InpTrendFast >= InpTrendSlow)
   {
      Print("Invalid trend EMA periods");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpEntryEma <= 0 || InpAdxPeriod <= 0 || InpAtrPeriod <= 0)
   {
      Print("Invalid indicator periods");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpMinADX < 0.0 || InpSlAtr <= 0.0 || InpTpAtr <= InpSlAtr)
   {
      Print("Invalid ADX / ATR parameters");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpStartHour < 0 || InpStartHour > 23 || InpEndHour < 0 || InpEndHour > 23)
   {
      Print("Invalid session hours");
      return INIT_PARAMETERS_INCORRECT;
   }

   hTrendFast = iMA(_Symbol, InpTrendTF, InpTrendFast, 0, MODE_EMA, PRICE_CLOSE);
   hTrendSlow = iMA(_Symbol, InpTrendTF, InpTrendSlow, 0, MODE_EMA, PRICE_CLOSE);
   hAdx       = iADX(_Symbol, InpTrendTF, InpAdxPeriod);
   hEntryEma  = iMA(_Symbol, InpEntryTF, InpEntryEma, 0, MODE_EMA, PRICE_CLOSE);
   hAtr       = iATR(_Symbol, InpEntryTF, InpAtrPeriod);
   if(hTrendFast == INVALID_HANDLE || hTrendSlow == INVALID_HANDLE ||
      hAdx == INVALID_HANDLE || hEntryEma == INVALID_HANDLE || hAtr == INVALID_HANDLE)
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
   if(hTrendFast != INVALID_HANDLE) IndicatorRelease(hTrendFast);
   if(hTrendSlow != INVALID_HANDLE) IndicatorRelease(hTrendSlow);
   if(hAdx       != INVALID_HANDLE) IndicatorRelease(hAdx);
   if(hEntryEma  != INVALID_HANDLE) IndicatorRelease(hEntryEma);
   if(hAtr       != INVALID_HANDLE) IndicatorRelease(hAtr);
}

//+------------------------------------------------------------------+
// 1 = uptrend, -1 = downtrend, 0 = no tradeable trend
int GetTrend()
{
   double fast[1], slow[1], adx[1];
   if(CopyBuffer(hTrendFast, 0, 1, 1, fast) != 1) return 0;
   if(CopyBuffer(hTrendSlow, 0, 1, 1, slow) != 1) return 0;
   if(CopyBuffer(hAdx, 0, 1, 1, adx) != 1) return 0;
   if(adx[0] < InpMinADX) return 0;

   double close = iClose(_Symbol, InpTrendTF, 1);
   if(fast[0] > slow[0] && close > fast[0]) return 1;
   if(fast[0] < slow[0] && close < fast[0]) return -1;
   return 0;
}

//+------------------------------------------------------------------+
double CurrentAtrPoints()
{
   double atr[1];
   if(CopyBuffer(hAtr, 0, 1, 1, atr) != 1) return 0.0;
   return atr[0] / _Point;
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

   if(!EA_IsNewBar(_Symbol, InpEntryTF, lastEntryBar)) return;
   if(InpUseSession && !EA_IsSessionActive(InpStartHour, InpEndHour)) return;
   if(InpMaxSpreadPoints > 0 && EA_SpreadPoints(_Symbol) > InpMaxSpreadPoints) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;
   if(!DailyGuardOK()) return;

   int trend = GetTrend();
   if(trend == 0) return;

   double atrPts = CurrentAtrPoints();
   if(atrPts <= 0.0) return;
   double slPts = atrPts * InpSlAtr;
   double tpPts = atrPts * InpTpAtr;
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double ema[1];
   if(CopyBuffer(hEntryEma, 0, 1, 1, ema) != 1) return;
   double close = iClose(_Symbol, InpEntryTF, 1);
   double open  = iOpen(_Symbol, InpEntryTF, 1);
   double high  = iHigh(_Symbol, InpEntryTF, 1);
   double low   = iLow(_Symbol, InpEntryTF, 1);
   double pullback = InpPullbackPoints * _Point;

   bool buySignal  = (trend > 0 && low  <= ema[0] + pullback && close > ema[0] && close > open);
   bool sellSignal = (trend < 0 && high >= ema[0] - pullback && close < ema[0] && close < open);
   if(!buySignal && !sellSignal) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPts)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   if(buySignal)
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price,
                             price - slPts * _Point, price + tpPts * _Point, "GoldPB buy"))
         Print("Buy failed: ", trade.ResultRetcodeDescription());
   }
   else
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price,
                             price + slPts * _Point, price - tpPts * _Point, "GoldPB sell"))
         Print("Sell failed: ", trade.ResultRetcodeDescription());
   }
}
