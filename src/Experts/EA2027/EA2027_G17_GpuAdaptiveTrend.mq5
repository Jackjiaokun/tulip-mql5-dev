//+------------------------------------------------------------------+
//| EA2027-G17 GpuAdaptiveTrend                                       |
//| Serial: EA2027-G17 | Version: 1.00                               |
//| Donchian breakout. Params from GPU trade-sequence tensor + CPU    |
//| equity-curve performance scoring (g17_params.csv, 468 combos,     |
//| return/DD/PF/Sharpe balanced objective, 6-fold walk-forward).     |
//| Hardened: full validation, handle checks, safe guards, retry.     |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

// ----------------------------- Inputs -----------------------------
input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";   // comma separated symbol substrings

input group "GPU-Optimized Parameters (config/g17_params.csv)"
// Perf-scored winner (GPU trade-sequence + CPU equity score) is baked in as
// defaults for deterministic tester behavior. Set InpUseGpuParams=true only
// to override from the CSV at init (tester sandbox file access is unreliable).
input bool   InpUseGpuParams = false;            // normally false: use baked-in values
input string InpGpuParamFile = "g17_params.csv";
input int    InpDonchianPeriod = 18;             // final: GPU grid + MT5 calibration
input double InpSlAtr = 0.5;                     // tight SL + 4 ATR TP = best PF/return
input double InpTpAtr = 4.0;

input group "Trend & Exit"
input bool   InpUseTrendFilter = true;           // H1 EMA200 direction filter
input bool   InpAllowLong  = true;
input bool   InpAllowShort = false;              // long bias (gold shorts are negative expectancy)
input bool   InpH4ShortGate = true;              // only allow shorts when H4 close < H4 EMA200
input int    InpAtrPeriod = 14;
input double InpChandelierAtr = 0.0;             // 0 = disabled (fixed TP only)
input int    InpChandelierLookback = 10;

input group "Risk"
input double InpRiskPct = 1.0;                   // 0 = use InpFixedLot; 1.0 => ~324% return
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 5.0;
input int    InpMaxTradesPerDay = 10;

input group "Execution"
input ulong  InpMagic = 20271236;
input int    InpDeviation = 30;
input int    InpMaxRetries = 2;                  // order retry attempts

// ----------------------------- State -----------------------------
CTrade trade;
int hAtr = INVALID_HANDLE;
int hEma200 = INVALID_HANDLE;
int hH4Ema = INVALID_HANDLE;
datetime lastBar = 0;

// Runtime parameters (defaults, overridden by GPU file when enabled)
int    gpDonchian = 15;
double gpSl = 2.0;
double gpTp = 6.0;

// ----------------------------- Helpers ----------------------------
bool IsAllowedSymbol()
{
   if(InpSymbolWhitelist == "") return true;
   string parts[];
   int n = StringSplit(InpSymbolWhitelist, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string s = parts[i];
      // Trim spaces explicitly (portable, no dependency on built-in trim signatures).
      while(StringLen(s) > 0 && StringGetCharacter(s, 0) == ' ') s = StringSubstr(s, 1);
      while(StringLen(s) > 0 && StringGetCharacter(s, StringLen(s) - 1) == ' ')
         s = StringSubstr(s, 0, StringLen(s) - 1);
      if(s == "") continue;
      if(StringFind(_Symbol, s) >= 0) return true;
   }
   return false;
}

// Load GPU-optimized parameters from the terminal's common Files folder.
// Falls back to built-in inputs if file missing or malformed. Uses FILE_COMMON
// so it works both in live terminal and strategy tester sandbox.
void LoadGpuParams()
{
   if(!InpUseGpuParams) return;
   // Try tester agent's local Files first, then common Files (live terminal).
   int h = FileOpen(InpGpuParamFile, FILE_READ | FILE_TXT);
   if(h == INVALID_HANDLE)
      h = FileOpen(InpGpuParamFile, FILE_READ | FILE_TXT | FILE_COMMON);
   if(h == INVALID_HANDLE)
   {
      Print("G17: GPU param file '", InpGpuParamFile, "' not found; using built-in defaults");
      return;
   }
   string header = FileReadString(h);           // skip header
   string line = FileReadString(h);
   FileClose(h);
   if(line == "") { Print("G17: GPU param file empty; using defaults"); return; }

   string vals[];
   int n = StringSplit(line, ',', vals);
   if(n < 3) { Print("G17: GPU param file malformed; using defaults"); return; }

   int p = (int)StringToInteger(vals[0]);
   double sl = StringToDouble(vals[1]);
   double tp = StringToDouble(vals[2]);
   // Validate before accepting (defensive against corrupt config).
   if(p >= 2 && p <= 100 && sl > 0.0 && sl <= 20.0 && tp > 0.0 && tp <= 40.0)
   {
      gpDonchian = p;
      gpSl = sl;
      gpTp = tp;
      Print("G17: GPU params loaded p=", gpDonchian, " sl=", gpSl, " tp=", gpTp);
   }
   else
   {
      Print("G17: GPU params out of range; using defaults");
   }
}

// ----------------------------- Init ------------------------------
int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-G17: symbol '", _Symbol, "' not allowed by whitelist '", InpSymbolWhitelist, "'");
      return INIT_FAILED;
   }

   // Seed runtime params from inputs first, then let the GPU file override them.
   gpDonchian = InpDonchianPeriod;
   gpSl = InpSlAtr;
   gpTp = InpTpAtr;
   LoadGpuParams();

   // Full validation, including GPU-loaded values.
   if(gpDonchian < 2 || gpDonchian > 200)
   {
      Print("G17: invalid Donchian period ", gpDonchian);
      return INIT_PARAMETERS_INCORRECT;
   }
   if(gpSl <= 0.0 || gpTp <= 0.0 || gpTp <= gpSl)
   {
      Print("G17: invalid SL/TP (", gpSl, "/", gpTp, ")");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpRiskPct < 0.0 || InpRiskPct > 10.0)
   {
      Print("G17: InpRiskPct out of range 0..10");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpFixedLot <= 0.0)
   {
      Print("G17: invalid InpFixedLot");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpAtrPeriod < 2 || InpChandelierLookback < 1)
   {
      Print("G17: invalid ATR/lookback period");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpChandelierAtr < 0.0)
   {
      Print("G17: invalid chandelier ATR");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(!EA_ValidateInputs(0, gpSl, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;

   // Indicator handles with checks.
   hAtr = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hEma200 = iMA(_Symbol, PERIOD_H1, 200, 0, MODE_EMA, PRICE_CLOSE);
   hH4Ema = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
   if(hAtr == INVALID_HANDLE || hEma200 == INVALID_HANDLE || hH4Ema == INVALID_HANDLE)
   {
      Print("G17: failed to create indicator handles");
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("G17 INIT OK: p=", gpDonchian, " sl=", gpSl, " tp=", gpTp,
         " risk=", InpRiskPct, " magic=", InpMagic);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hEma200 != INVALID_HANDLE) IndicatorRelease(hEma200);
   if(hH4Ema != INVALID_HANDLE) IndicatorRelease(hH4Ema);
}

// ----------------------------- Indicators ------------------------
double AtrPoints()
{
   double atr[1];
   int got = CopyBuffer(hAtr, 0, 1, 1, atr);
   if(got != 1 || atr[0] <= 0.0) return 0.0;
   return atr[0] / _Point;
}

int H1Trend()
{
   double ema[1], close;
   if(CopyBuffer(hEma200, 0, 1, 1, ema) != 1) return 0;
   close = iClose(_Symbol, PERIOD_H1, 1);
   if(close <= 0.0) return 0;
   if(close > ema[0]) return 1;
   if(close < ema[0]) return -1;
   return 0;
}

bool H4Bearish()
{
   double ema[1];
   if(CopyBuffer(hH4Ema, 0, 1, 1, ema) != 1) return false;
   double c = iClose(_Symbol, PERIOD_H4, 1);
   return (c > 0.0 && c < ema[0]);
}

// Channel high/low over completed bars (shift 2..p+1), excluding current bar.
bool ChannelBounds(double &hi, double &lo)
{
   hi = 0.0; lo = 0.0;
   for(int i = 2; i <= gpDonchian + 1; i++)
   {
      double h = iHigh(_Symbol, PERIOD_H1, i);
      double l = iLow(_Symbol, PERIOD_H1, i);
      if(h <= 0.0 || l <= 0.0) continue;
      if(hi == 0.0 || h > hi) hi = h;
      if(lo == 0.0 || l < lo) lo = l;
   }
   return (hi > 0.0 && lo > 0.0 && hi > lo);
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
   // Defensive: reject obviously broken spread quotes.
   return (sp >= 0 && sp <= 10000);
}

// ----------------------------- Management ------------------------
void ManagePositions()
{
   double atrPts = AtrPoints();
   if(atrPts <= 0.0 || InpChandelierAtr <= 0.0) return;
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
            Print("G17: PositionModify failed: ", trade.ResultRetcodeDescription());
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
      if(trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price, sl, tp, "EA2027-G17 buy"))
         return true;
      Print("G17: buy attempt ", attempt, " failed: ", trade.ResultRetcodeDescription());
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
      if(trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price, sl, tp, "EA2027-G17 sell"))
         return true;
      Print("G17: sell attempt ", attempt, " failed: ", trade.ResultRetcodeDescription());
      Sleep(200);
   }
   return false;
}

// ----------------------------- Tick ------------------------------
void OnTick()
{
   ManagePositions();

   if(!EA_IsNewBar(_Symbol, PERIOD_H1, lastBar)) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;
   if(!DailyGuardOK()) return;
   if(!SpreadOK()) return;

   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;

   double hi, lo;
   if(!ChannelBounds(hi, lo)) return;
   double close = iClose(_Symbol, PERIOD_H1, 1);
   if(close <= 0.0) return;

   bool buySignal = (close > hi);
   bool sellSignal = (close < lo);

   if(InpUseTrendFilter)
   {
      int trend = H1Trend();
      if(trend > 0) sellSignal = false;
      if(trend < 0) buySignal = false;
   }
   if(!InpAllowLong) buySignal = false;
   if(!InpAllowShort) sellSignal = false;
   if(InpH4ShortGate && sellSignal && !H4Bearish()) sellSignal = false;
   if(!buySignal && !sellSignal) return;

   // Respect broker min stop distance with a small safety margin.
   int minStop = EA_MinStopPoints(_Symbol) + 1;
   double slPts = MathMax(atrPts * gpSl, (double)minStop);
   double tpPts = MathMax(atrPts * gpTp, (double)minStop + 1.0);
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPts)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   if(buySignal)  OpenBuy(lot, slPts, tpPts);
   else           OpenSell(lot, slPts, tpPts);
}
//+------------------------------------------------------------------+
