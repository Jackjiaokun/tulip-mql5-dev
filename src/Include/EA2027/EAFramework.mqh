//+------------------------------------------------------------------+
//| EA2027 shared helpers                                             |
//| Hardened baseline: numeric safety, symbol readiness, order                 |
//| diagnostics and position accounting. All pre-existing function            |
//| signatures are preserved for backward compatibility with all EAs.         |
//+------------------------------------------------------------------+
#ifndef __EA2027_FRAMEWORK_MQH__
#define __EA2027_FRAMEWORK_MQH__

// EA2027 shared library release version: 1.01-1221 (2026-12-21)
#define EA2027_LIB_VERSION "1.01-1221"

#include <Trade/Trade.mqh>
#include <EA2027/MathGuard.mqh>

// Return current spread in points for a symbol; falls back to Ask-Bid when
// SYMBOL_SPREAD is unavailable (some brokers/symbols report 0).
int EA_SpreadPoints(const string symbol)
{
   if(symbol == "") return 0;
   long s = SymbolInfoInteger(symbol, SYMBOL_SPREAD);
   if(s <= 0)
   {
      double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
      if(ask > 0.0 && bid > 0.0 && ask >= bid)
      {
         double pt = SymbolInfoDouble(symbol, SYMBOL_POINT);
         if(pt > 0.0) s = (long)MathFloor((ask - bid) / pt + 0.5);
      }
   }
   if(s < 0 || s > 100000000) s = 0;
   return (int)s;
}

// True once per new bar on the selected timeframe.
bool EA_IsNewBar(const string symbol, const ENUM_TIMEFRAMES tf, datetime &lastSeen)
{
   if(symbol == "") return false;
   datetime t = iTime(symbol, tf, 0);
   if(t <= 0) return false;
   if(t == lastSeen) return false;
   lastSeen = t;
   return true;
}

// Normalize volume to the broker's min/max/step constraints.
double EA_NormalizeLot(const string symbol, double lot)
{
   if(symbol == "" || !EA_IsFinite(lot)) return 0.0;
   double minLot  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double step    = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   if(!EA_IsFinite(step) || step <= 0.0) step = 0.01;
   if(!EA_IsFinite(minLot) || minLot <= 0.0) minLot = step;
   if(!EA_IsFinite(maxLot) || maxLot <= 0.0) maxLot = 100.0;
   if(maxLot < minLot) maxLot = minLot;
   lot = MathFloor(lot / step + 0.5) * step;
   lot = MathMax(minLot, MathMin(maxLot, lot));
   if(!EA_IsFinite(lot)) return 0.0;
   return NormalizeDouble(lot, EA_StepDigits(step));
}

// Convert a risk percentage into lots using SL distance in points.
double EA_LotFromRisk(const string symbol, const double riskPct, const double slPoints)
{
   if(symbol == "" || !EA_IsFinite(riskPct) || !EA_IsFinite(slPoints)) return 0.0;
   if(riskPct <= 0.0 || slPoints <= 0.0) return 0.0;
   double balance  = AccountInfoDouble(ACCOUNT_BALANCE);
   double tickVal  = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   if(!EA_IsFinite(balance) || !EA_IsFinite(tickVal) || !EA_IsFinite(tickSize)) return 0.0;
   if(balance <= 0.0 || tickVal <= 0.0 || tickSize <= 0.0) return 0.0;
   double riskMoney = balance * riskPct / 100.0;
   double lossPerLot = (slPoints * _Point / tickSize) * tickVal;
   if(!EA_IsFinite(lossPerLot) || lossPerLot <= 0.0) return 0.0;
   return EA_NormalizeLot(symbol, riskMoney / lossPerLot);
}

// Broker minimum stop/freeze distance in points.
int EA_MinStopPoints(const string symbol)
{
   if(symbol == "") return 0;
   long stops  = SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long freeze = SymbolInfoInteger(symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   if(stops < 0) stops = 0;
   if(freeze < 0) freeze = 0;
   long m = MathMax(stops, freeze);
   if(m > 100000000) m = 0;
   return (int)m;
}

// Respect broker stop/freeze levels and reject non-finite distances.
bool EA_ValidStops(const string symbol, const double slPoints, const double tpPoints)
{
   if(symbol == "" || !EA_IsFinite(slPoints) || !EA_IsFinite(tpPoints)) return false;
   if(slPoints < 0.0 || tpPoints < 0.0) return false;
   long minPts = (long)EA_MinStopPoints(symbol);
   if(slPoints > 0.0 && slPoints < minPts) return false;
   if(tpPoints > 0.0 && tpPoints < minPts) return false;
   return true;
}

// True when a position with the given magic exists on the symbol.
bool EA_HasPosition(const string symbol, const ulong magic)
{
   if(symbol == "") return false;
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

// Count open positions for symbol + magic (0 when unavailable).
int EA_CountPositions(const string symbol, const ulong magic)
{
   if(symbol == "") return 0;
   CPositionInfo pos;
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != symbol) continue;
      if(pos.Magic() != magic) continue;
      count++;
   }
   return count;
}

// True when the symbol is selected, tradable and quotes are valid.
bool EA_SymbolReady(const string symbol)
{
   if(symbol == "") return false;
   if(!SymbolInfoInteger(symbol, SYMBOL_SELECT)) return false;
   long mode = SymbolInfoInteger(symbol, SYMBOL_TRADE_MODE);
   if(mode == SYMBOL_TRADE_MODE_DISABLED) return false;
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   double pt  = SymbolInfoDouble(symbol, SYMBOL_POINT);
   if(!EA_IsFinite(ask) || !EA_IsFinite(bid) || !EA_IsFinite(pt)) return false;
   return (ask > 0.0 && bid > 0.0 && ask >= bid && pt > 0.0);
}

// maxSpread <= 0 means "no spread cap" (matches existing EA convention).
bool EA_SpreadOk(const string symbol, const int maxSpread)
{
   if(maxSpread <= 0) return true;
   return EA_SpreadPoints(symbol) <= maxSpread;
}

// Basic input sanity check; writes reasons into the log.
bool EA_ValidateInputs(const int maxSpread, const double slAtr, const double riskPct, const double fixedLot)
{
   bool ok = true;
   if(maxSpread < 0)     { Print("Invalid InpMaxSpreadPoints"); ok = false; }
   if(!EA_IsFinite(slAtr) || slAtr <= 0.0) { Print("Invalid InpSlAtr"); ok = false; }
   if(!EA_IsFinite(riskPct) || riskPct < 0.0 || riskPct > 10.0) { Print("InpRiskPct out of range 0..10"); ok = false; }
   if(!EA_IsFinite(fixedLot) || fixedLot <= 0.0) { Print("Invalid InpFixedLot"); ok = false; }
   return ok;
}

// True when current broker time is inside [startHour, endHour). Overnight ranges supported.
bool EA_IsSessionActive(const int startHour, const int endHour)
{
   if(startHour < 0 || startHour > 23 || endHour < 0 || endHour > 23) return false;
   MqlDateTime tm;
   if(!TimeToStruct(TimeCurrent(), tm)) return false;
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
   if(symbol == "") return false;
   string dayStr = TimeToString(TimeCurrent(), TIME_DATE);
   datetime dayStart = StringToTime(dayStr);
   if(dayStart <= 0) return false;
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
   return EA_IsFinite(profit);
}

// Percentage drawdown of current equity from caller-supplied peak (updated in place).
double EA_EquityDrawdownPct(double &peakEquity)
{
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(!EA_IsFinite(eq) || eq <= 0.0) return 0.0;
   if(!EA_IsFinite(peakEquity) || eq > peakEquity) peakEquity = eq;
   if(peakEquity <= 0.0) return 0.0;
   return EA_Clamp((peakEquity - eq) / peakEquity * 100.0, 0.0, 100.0);
}

// Human-readable trade result retcode for diagnostics.
string EA_RetcodeText(const uint retcode)
{
   switch(retcode)
   {
      case TRADE_RETCODE_REQUOTE:          return "requote";
      case TRADE_RETCODE_REJECT:           return "reject";
      case TRADE_RETCODE_CANCEL:           return "cancel";
      case TRADE_RETCODE_PLACED:           return "placed";
      case TRADE_RETCODE_DONE:             return "done";
      case TRADE_RETCODE_DONE_PARTIAL:     return "done_partial";
      case TRADE_RETCODE_ERROR:            return "error";
      case TRADE_RETCODE_TIMEOUT:          return "timeout";
      case TRADE_RETCODE_INVALID:          return "invalid";
      case TRADE_RETCODE_INVALID_VOLUME:   return "invalid_volume";
      case TRADE_RETCODE_INVALID_PRICE:    return "invalid_price";
      case TRADE_RETCODE_INVALID_STOPS:    return "invalid_stops";
      case TRADE_RETCODE_TRADE_DISABLED:   return "trade_disabled";
      case TRADE_RETCODE_MARKET_CLOSED:    return "market_closed";
      case TRADE_RETCODE_NO_MONEY:         return "no_money";
      case TRADE_RETCODE_PRICE_CHANGED:    return "price_changed";
      case TRADE_RETCODE_PRICE_OFF:        return "price_off";
      case TRADE_RETCODE_INVALID_EXPIRATION: return "invalid_expiration";
      case TRADE_RETCODE_ORDER_CHANGED:    return "order_changed";
      case TRADE_RETCODE_TOO_MANY_REQUESTS: return "too_many_requests";
      case TRADE_RETCODE_NO_CHANGES:       return "no_changes";
      case TRADE_RETCODE_SERVER_DISABLES_AT: return "server_disables_at";
      case TRADE_RETCODE_CLIENT_DISABLES_AT: return "client_disables_at";
      case TRADE_RETCODE_LOCKED:           return "locked";
      case TRADE_RETCODE_FROZEN:           return "frozen";
      case TRADE_RETCODE_INVALID_FILL:     return "invalid_fill";
      case TRADE_RETCODE_CONNECTION:       return "connection";
      case TRADE_RETCODE_ONLY_REAL:        return "only_real";
      case TRADE_RETCODE_LIMIT_ORDERS:     return "limit_orders";
      case TRADE_RETCODE_LIMIT_VOLUME:     return "limit_volume";
      case TRADE_RETCODE_INVALID_ORDER:    return "invalid_order";
      case TRADE_RETCODE_POSITION_CLOSED:  return "position_closed";
      default:                             return "unknown(" + IntegerToString(retcode) + ")";
   }
}

// Consistent diagnostic prefix across framework consumers.
void EA_Log(const string tag, const string msg)
{
   PrintFormat("[EA2027 %s][%s] %s", EA2027_LIB_VERSION, tag, msg);
}

#endif // __EA2027_FRAMEWORK_MQH__
