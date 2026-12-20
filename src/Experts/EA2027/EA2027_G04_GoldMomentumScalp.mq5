//+------------------------------------------------------------------+
//| EA2027-G04 GoldMomentumScalp                                      |
//| Serial: EA2027-G04 | Version: 1.00                               |
//| M5 momentum scalp: higher frequency + larger exposure.            |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";   // comma separated symbol substrings, no spaces
input bool   InpUseSession = true;
input int    InpStartHour = 7;                  // broker time, inclusive
input int    InpEndHour   = 21;                 // broker time, exclusive

input group "Momentum (M5)"
input int    InpFastEma = 9;
input int    InpSlowEma = 21;
input int    InpPullbackPoints = 30;            // pullback depth to EMA21
input int    InpRsiPeriod = 7;
input bool   InpUseRsiFilter = false;           // off by default to keep trade volume high
input double InpRsiBuyLevel = 52.0;
input double InpRsiSellLevel = 48.0;
input bool   InpUseTrendFilter = true;          // H1 EMA200 direction
input bool   InpAllowSell = true;               // disable for long-only gold bias

input group "Risk - AGGRESSIVE"
input int    InpAtrPeriod = 14;
input int    InpAdxPeriod = 14;
input double InpMinADX = 20.0;                  // require H1 trend strength
input double InpSlAtr = 1.0;
input double InpTpAtr = 2.0;
input int    InpMinAtrPoints = 30;
input double InpRiskPct = 1.0;                  // 1% per trade (2x G01/G02/G03)
input double InpFixedLot = 0.20;                // 2x previous default
input int    InpMaxSpreadPoints = 300;
input double InpMaxDailyLossPct = 5.0;          // higher tolerance for scalp book
input int    InpMaxTradesPerDay = 10;           // higher frequency

input group "Management"
input ulong  InpMagic = 20271223;
input int    InpDeviation = 30;
input bool   InpUseBE = true;
input double InpBEStartATR = 0.5;
input int    InpBEBufferPoints = 15;
input bool   InpUseTrailing = true;
input double InpTrailATR = 0.8;
input double InpTrailStepATR = 0.3;

CTrade trade;
int hFast = INVALID_HANDLE;
int hSlow = INVALID_HANDLE;
int hRsi  = INVALID_HANDLE;
int hH1Ema200 = INVALID_HANDLE;
int hAtr  = INVALID_HANDLE;
int hAdx  = INVALID_HANDLE;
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
      Print("EA2027-G04 GoldMomentumScalp: symbol '", _Symbol, "' not in whitelist '", InpSymbolWhitelist, "'");
      return INIT_FAILED;
   }
   if(!EA_ValidateInputs(InpMaxSpreadPoints, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;
   if(InpFastEma <= 0 || InpSlowEma <= 0 || InpFastEma >= InpSlowEma ||
      InpRsiPeriod <= 0 || InpAtrPeriod <= 0)
   {
      Print("Invalid indicator periods");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpMinAtrPoints < 0 || InpRsiBuyLevel <= InpRsiSellLevel)
   {
      Print("Invalid ATR/RSI thresholds");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpStartHour < 0 || InpStartHour > 23 || InpEndHour < 1 || InpEndHour > 24 ||
      InpEndHour <= InpStartHour)
   {
      Print("Invalid session hours");
      return INIT_PARAMETERS_INCORRECT;
   }

   hFast = iMA(_Symbol, PERIOD_M5, InpFastEma, 0, MODE_EMA, PRICE_CLOSE);
   hSlow = iMA(_Symbol, PERIOD_M5, InpSlowEma, 0, MODE_EMA, PRICE_CLOSE);
   hRsi  = iRSI(_Symbol, PERIOD_M5, InpRsiPeriod, PRICE_CLOSE);
   hH1Ema200 = iMA(_Symbol, PERIOD_H1, 200, 0, MODE_EMA, PRICE_CLOSE);
   hAtr  = iATR(_Symbol, PERIOD_M5, InpAtrPeriod);
   hAdx  = iADX(_Symbol, PERIOD_H1, InpAdxPeriod);
   if(hFast == INVALID_HANDLE || hSlow == INVALID_HANDLE || hRsi == INVALID_HANDLE ||
      hH1Ema200 == INVALID_HANDLE || hAtr == INVALID_HANDLE || hAdx == INVALID_HANDLE)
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
   if(hFast != INVALID_HANDLE) IndicatorRelease(hFast);
   if(hSlow != INVALID_HANDLE) IndicatorRelease(hSlow);
   if(hRsi  != INVALID_HANDLE) IndicatorRelease(hRsi);
   if(hH1Ema200 != INVALID_HANDLE) IndicatorRelease(hH1Ema200);
   if(hAtr  != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hAdx  != INVALID_HANDLE) IndicatorRelease(hAdx);
}

//+------------------------------------------------------------------+
double CurrentAtrPoints()
{
   double atr[1];
   if(CopyBuffer(hAtr, 0, 1, 1, atr) != 1) return 0.0;
   return atr[0] / _Point;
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

   if(!EA_IsNewBar(_Symbol, PERIOD_M5, lastBar)) return;
   if(InpUseSession && !EA_IsSessionActive(InpStartHour, InpEndHour)) return;
   if(EA_SpreadPoints(_Symbol) > InpMaxSpreadPoints) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;
   if(!DailyGuardOK()) return;

   double adx[1];
   if(CopyBuffer(hAdx, 0, 1, 1, adx) != 1) return;
   if(adx[0] < InpMinADX) return;

   double atrPts = CurrentAtrPoints();
   if(atrPts < InpMinAtrPoints) return;

   double fast[2], slow[2];
   if(CopyBuffer(hFast, 0, 1, 2, fast) != 2) return;
   if(CopyBuffer(hSlow, 0, 1, 2, slow) != 2) return;

   bool crossUp = (fast[1] <= slow[1] && fast[0] > slow[0]);
   bool crossDn = (fast[1] >= slow[1] && fast[0] < slow[0]);
   bool buySignal  = crossUp;
   bool sellSignal = crossDn;

   if(InpUseTrendFilter)
   {
      int trend = TrendDirection();
      if(trend > 0) sellSignal = false;
      if(trend < 0) buySignal  = false;
   }
   if(!InpAllowSell) sellSignal = false;
   if(!buySignal && !sellSignal) return;

   double slPts = MathMax(atrPts * InpSlAtr, EA_MinStopPoints(_Symbol));
   double tpPts = MathMax(atrPts * InpTpAtr, (double)EA_MinStopPoints(_Symbol) + 1.0);
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPts)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   if(buySignal)
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price,
                             price - slPts * _Point, price + tpPts * _Point, "EA2027-G04 buy"))
         Print("Buy failed: ", trade.ResultRetcodeDescription());
   }
   else
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price,
                             price + slPts * _Point, price - tpPts * _Point, "EA2027-G04 sell"))
         Print("Sell failed: ", trade.ResultRetcodeDescription());
   }
}
