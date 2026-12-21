//+------------------------------------------------------------------+
//| EA2027 shared helpers                                             |
//+------------------------------------------------------------------+
#ifndef __EA2027_FRAMEWORK_MQH__
#define __EA2027_FRAMEWORK_MQH__

// EA2027 shared library release version: 1.01-1221 (2026-12-21)
#define EA2027_LIB_VERSION "1.01-1221"

#include <Trade/Trade.mqh>

// Return current spread in points for a symbol.
int EA_SpreadPoints(const string symbol)
{
   long s = SymbolInfoInteger(symbol, SYMBOL_SPREAD);
   if(s < 0) s = 0;
   return (int)s;
}

// True once per new bar on the selected timeframe.
bool EA_IsNewBar(const string symbol, const ENUM_TIMEFRAMES tf, datetime &lastSeen)
{
   datetime t = iTime(symbol, tf, 0);
   if(t <= 0) return false;
   if(t == lastSeen) return false;
   lastSeen = t;
   return true;
}

// Normalize volume to the broker's min/max/step constraints.
double EA_NormalizeLot(const string symbol, double lot)
{
   double minLot  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double step    = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0.0) step = 0.01;
   if(minLot <= 0.0) minLot = step;
   if(maxLot <= 0.0) maxLot = 100.0;
   lot = MathFloor(lot / step + 0.5) * step;
   lot = MathMax(minLot, MathMin(maxLot, lot));
   return NormalizeDouble(lot, 2);
}

// Convert a risk percentage into lots using SL distance in points.
double EA_LotFromRisk(const string symbol, const double riskPct, const double slPoints)
{
   if(riskPct <= 0.0 || slPoints <= 0.0) return 0.0;
   double balance  = AccountInfoDouble(ACCOUNT_BALANCE);
   double tickVal  = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   if(balance <= 0.0 || tickVal <= 0.0 || tickSize <= 0.0) return 0.0;
   double riskMoney = balance * riskPct / 100.0;
   double lossPerLot = (slPoints * _Point / tickSize) * tickVal;
   if(lossPerLot <= 0.0) return 0.0;
   return EA_NormalizeLot(symbol, riskMoney / lossPerLot);
}

// Broker minimum stop/freeze distance in points.
int EA_MinStopPoints(const string symbol)
{
   long stops  = SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long freeze = SymbolInfoInteger(symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   return (int)MathMax(stops, freeze);
}

// Respect broker stop/freeze levels.
bool EA_ValidStops(const string symbol, const double slPoints, const double tpPoints)
{
   long stops  = SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long freeze = SymbolInfoInteger(symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   long minPts = MathMax(stops, freeze);
   if(slPoints > 0.0 && slPoints < minPts) return false;
   if(tpPoints > 0.0 && tpPoints < minPts) return false;
   return true;
}

// True when a position with the given magic exists on the symbol.
bool EA_HasPosition(const string symbol, const ulong magic)
{
   CPositionInfo pos;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != symbol) continue;
      if(pos.Magic() != magic) continue;
      return true;
   }
   return false;
}

// Basic input sanity check; writes reasons into the log.
bool EA_ValidateInputs(const int maxSpread, const double slAtr, const double riskPct, const double fixedLot)
{
   bool ok = true;
   if(maxSpread < 0)     { Print("Invalid InpMaxSpreadPoints"); ok = false; }
   if(slAtr <= 0.0)      { Print("Invalid InpSlAtr"); ok = false; }
   if(riskPct < 0.0 || riskPct > 10.0) { Print("InpRiskPct out of range 0..10"); ok = false; }
   if(fixedLot <= 0.0)   { Print("Invalid InpFixedLot"); ok = false; }
   return ok;
}

// True when current broker time is inside [startHour, endHour). Overnight ranges supported.
bool EA_IsSessionActive(const int startHour, const int endHour)
{
   MqlDateTime tm;
   TimeToStruct(TimeCurrent(), tm);
   int h = tm.hour;
   if(startHour == endHour) return true;
   if(startHour < endHour)  return (h >= startHour && h < endHour);
   return (h >= startHour || h < endHour);
}

// Closed-order statistics for the current broker day.
bool EA_DayStats(const string symbol, const ulong magic, double &profit, int &count)
{
   profit = 0.0;
   count  = 0;
   datetime dayStart = StringToTime(TimeToString(TimeCurrent(), TIME_DATE));
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = HistoryDealSelect(i);
      if(ticket == 0) continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != symbol) continue;
      if((long)HistoryDealGetInteger(ticket, DEAL_MAGIC) != (long)magic) continue;
      if((datetime)HistoryDealGetInteger(ticket, DEAL_TIME) < dayStart) continue;
      long entry = HistoryDealGetInteger(ticket, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT) continue;
      profit += HistoryDealGetDouble(ticket, DEAL_PROFIT);
      profit += HistoryDealGetDouble(ticket, DEAL_SWAP);
      profit += HistoryDealGetDouble(ticket, DEAL_COMMISSION);
      count++;
   }
   return true;
}

#endif // __EA2027_FRAMEWORK_MQH__
