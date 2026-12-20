//+------------------------------------------------------------------+
//| EA2027-G03 GoldMeanReversion                                      |
//| Serial: EA2027-G03 | Version: 1.00                               |
//| H1 range filter + M15 Bollinger/RSI reversal, target middle band. |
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

input group "Regime (H1)"
input int    InpAdxPeriod = 14;
input double InpMaxADX = 20.0;                  // only trade when H1 is ranging

input group "Entry (M15)"
input int    InpBandsPeriod = 20;
input double InpBandsDeviation = 2.0;
input int    InpRsiPeriod = 14;
input double InpOversold = 30.0;
input double InpOverbought = 70.0;
input int    InpAtrPeriod = 14;
input int    InpMinTpPoints = 50;               // minimum distance to middle band

input group "Risk"
input double InpSlAtr = 1.5;                    // stop loss in ATR multiples
input double InpRiskPct = 0.5;                  // 0 = use InpFixedLot
input double InpFixedLot = 0.10;
input int    InpMaxSpreadPoints = 250;
input double InpMaxDailyLossPct = 3.0;          // 0 = disabled
input int    InpMaxTradesPerDay = 2;            // 0 = disabled

input group "Management"
input ulong  InpMagic = 20271222;
input int    InpDeviation = 30;
input bool   InpUseBE = true;
input double InpBEStartATR = 0.8;
input int    InpBEBufferPoints = 20;
input bool   InpUseTrailing = false;            // reversion trades target middle band

CTrade trade;
int hBands = INVALID_HANDLE;
int hRsi   = INVALID_HANDLE;
int hAdx   = INVALID_HANDLE;
int hAtr   = INVALID_HANDLE;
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
      Print("EA2027-G03 GoldMeanReversion: symbol '", _Symbol, "' not in whitelist '", InpSymbolWhitelist, "'");
      return INIT_FAILED;
   }
   if(!EA_ValidateInputs(InpMaxSpreadPoints, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;
   if(InpBandsPeriod <= 0 || InpRsiPeriod <= 0 || InpAtrPeriod <= 0 || InpAdxPeriod <= 0)
   {
      Print("Invalid indicator periods");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpBandsDeviation <= 0.0 || InpOversold <= 0.0 || InpOverbought >= 100.0 ||
      InpOversold >= InpOverbought)
   {
      Print("Invalid Bollinger/RSI parameters");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpMinTpPoints <= 0 || InpStartHour < 0 || InpStartHour > 23 || InpEndHour < 1 || InpEndHour > 24)
   {
      Print("Invalid TP/session parameters");
      return INIT_PARAMETERS_INCORRECT;
   }

   hBands = iBands(_Symbol, PERIOD_M15, InpBandsPeriod, 0, InpBandsDeviation, PRICE_CLOSE);
   hRsi   = iRSI(_Symbol, PERIOD_M15, InpRsiPeriod, PRICE_CLOSE);
   hAdx   = iADX(_Symbol, PERIOD_H1, InpAdxPeriod);
   hAtr   = iATR(_Symbol, PERIOD_M15, InpAtrPeriod);
   if(hBands == INVALID_HANDLE || hRsi == INVALID_HANDLE ||
      hAdx == INVALID_HANDLE || hAtr == INVALID_HANDLE)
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
   if(hBands != INVALID_HANDLE) IndicatorRelease(hBands);
   if(hRsi   != INVALID_HANDLE) IndicatorRelease(hRsi);
   if(hAdx   != INVALID_HANDLE) IndicatorRelease(hAdx);
   if(hAtr   != INVALID_HANDLE) IndicatorRelease(hAtr);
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
            double trail = bid - atrPts * 1.0 * _Point;
            if(trail > newSL + atrPts * 0.5 * _Point) newSL = trail;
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
            double trail = ask + atrPts * 1.0 * _Point;
            if(newSL == 0.0 || trail < newSL - atrPts * 0.5 * _Point) newSL = trail;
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
   if(InpUseSession && !EA_IsSessionActive(InpStartHour, InpEndHour)) return;
   if(EA_SpreadPoints(_Symbol) > InpMaxSpreadPoints) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;
   if(!DailyGuardOK()) return;

   // Regime filter: no mean reversion in a strong H1 trend.
   double adx[1];
   if(CopyBuffer(hAdx, 0, 1, 1, adx) != 1) return;
   if(adx[0] > InpMaxADX) return;

   double atrPts = CurrentAtrPoints();
   if(atrPts <= 0.0) return;

   double middle[1], upper[1], lower[1], rsi[1];
   if(CopyBuffer(hBands, 0, 1, 1, middle) != 1) return;
   if(CopyBuffer(hBands, 1, 1, 1, upper)   != 1) return;
   if(CopyBuffer(hBands, 2, 1, 1, lower)   != 1) return;
   if(CopyBuffer(hRsi,   0, 1, 1, rsi)     != 1) return;

   double close = iClose(_Symbol, PERIOD_M15, 1);
   double prev  = iClose(_Symbol, PERIOD_M15, 2);

   bool buySignal  = (close < lower[0] && rsi[0] < InpOversold && close > prev);
   bool sellSignal = (close > upper[0] && rsi[0] > InpOverbought && close < prev);
   if(!buySignal && !sellSignal) return;

   double slPts = atrPts * InpSlAtr;
   double price = buySignal ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                            : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double tpPts = MathAbs(middle[0] - price) / _Point;
   if(tpPts < InpMinTpPoints) return;
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPts)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   if(buySignal)
   {
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price,
                             price - slPts * _Point, price + tpPts * _Point, "EA2027-G03 buy"))
         Print("Buy failed: ", trade.ResultRetcodeDescription());
   }
   else
   {
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price,
                             price + slPts * _Point, price - tpPts * _Point, "EA2027-G03 sell"))
         Print("Sell failed: ", trade.ResultRetcodeDescription());
   }
}
