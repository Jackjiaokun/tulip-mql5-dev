//+------------------------------------------------------------------+
//| EA2027-G08 GpuDonchian                                            |
//| Serial: EA2027-G08 | Version: 1.00                               |
//| Donchian breakout with CUDA-optimized parameters, no spread cap.   |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";   // comma separated symbol substrings, no spaces

input group "Breakout (H1)"
input int    InpDonchianPeriod = 15;            // fallback; GPU optimizer sets gpDonchian
input bool   InpUseTrendFilter = true;          // H1 EMA200 direction
input int    InpAtrPeriod = 14;
input double InpSlAtr = 2.0;
input double InpTpAtr = 6.0;

input group "Risk"
input double InpRiskPct = 1.0;                  // 0 = use InpFixedLot
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 5.0;          // 0 = disabled
input int    InpMaxTradesPerDay = 10;           // 0 = disabled

input group "Management"
input double InpChandelierAtr = 3.0;        // fallback trailing distance in ATR
input int    InpChandelierLookback = 10;        // bars used for highest/lowest
input ulong  InpMagic = 20271227;
input int    InpDeviation = 30;

CTrade trade;
int hAtr = INVALID_HANDLE;
int hEma200 = INVALID_HANDLE;
datetime lastBar = 0;

// Parameters below were selected by scripts\gpu_optimize_g08.py on CUDA GPU
int gpDonchian = 15;
double gpSl = 2.0;
double gpTp = 6.0;
double gpChandelier = 3.0;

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
      Print("EA2027-G08 GpuDonchian: symbol '", _Symbol, "' not in whitelist '", InpSymbolWhitelist, "'");
      return INIT_FAILED;
   }
   if(!EA_ValidateInputs(0, gpSl, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;
   if(gpDonchian < 2 || InpAtrPeriod <= 0 || gpTp <= gpSl ||
      gpChandelier <= 0.0 || InpChandelierLookback < 1)
   {
      Print("Invalid Donchian/ATR/Chandelier parameters");
      return INIT_PARAMETERS_INCORRECT;
   }

   hAtr = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hEma200 = iMA(_Symbol, PERIOD_H1, 200, 0, MODE_EMA, PRICE_CLOSE);
   if(hAtr == INVALID_HANDLE || hEma200 == INVALID_HANDLE)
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
   if(hEma200 != INVALID_HANDLE) IndicatorRelease(hEma200);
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
double ChannelHigh()
{
   double hi = 0.0;
   for(int i = 2; i <= gpDonchian + 1; i++)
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
   for(int i = 2; i <= gpDonchian + 1; i++)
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
   double trailPoints = atrPts * gpChandelier;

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

   double hi = ChannelHigh();
   double lo = ChannelLow();
   if(hi <= 0.0 || lo <= 0.0 || hi <= lo) return;

   double close = iClose(_Symbol, PERIOD_H1, 1);
   bool buySignal  = (close > hi);
   bool sellSignal = (close < lo);

   if(InpUseTrendFilter)
   {
      int trend = TrendDirection();
      if(trend > 0) sellSignal = false;
      if(trend < 0) buySignal  = false;
   }
   if(!buySignal && !sellSignal) return;

   double slPts = atrPts * gpSl;
   double tpPts = atrPts * gpTp;
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPts)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   if(buySignal)
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price,
                             price - slPts * _Point, price + tpPts * _Point, "EA2027-G06 buy"))
         Print("Buy failed: ", trade.ResultRetcodeDescription());
   }
   else
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price,
                             price + slPts * _Point, price - tpPts * _Point, "EA2027-G06 sell"))
         Print("Sell failed: ", trade.ResultRetcodeDescription());
   }
}
