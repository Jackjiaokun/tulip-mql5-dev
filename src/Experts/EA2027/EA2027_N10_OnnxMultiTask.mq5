//+------------------------------------------------------------------+
//| EA2027-N10 OnnxMultiTask (ONNX slot 10 / multi-task)               |
//| Serial: EA2027-N10 | Version: 1.00                                |
//| NEW: multi-task network outputs [p_up, vol_hat]. FIRST slot that  |
//| predicts volatility. EA uses it for VOLATILITY-TARGETED sizing     |
//| (smaller lot when predicted vol is high).                          |
//| HYBRID EXIT targets ~200% return: early breakeven locks the win-   |
//| rate core, then an ATR TRAILING STOP lets winners RUN once profit  |
//| exceeds trailStart ATR (breakeven alone cuts profits too early).   |
//| 12 features reproduced bit-for-bit from onnx_train_n10.py.         |
//| This is an ENVIRONMENT demo (slot 10), not a production signal.    |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>
#include <EA2027/OnnxModel.mqh>
#include <EA2027/OnnxModelDataN10.mqh>

input group "ONNX Model (slot 10 - multi-task)"
input bool   InpUseEmbedded = true;
input string InpModelFile = "EA2027_N10.onnx";
input double InpBuyProb    = 0.58;       // OPT: min P(up) for long
input double InpSellProb   = 0.42;       // OPT: max P(up) for short

input group "Volatility-targeted sizing"
input bool   InpUseVolSizing = true;
input double InpVolRef     = 0.60;       // OPT: reference vol_hat for lot scaling
input double InpVolLotMin  = 0.4;        // min lot multiplier
input double InpVolLotMax  = 2.0;        // max lot multiplier

input group "Hybrid exit (breakeven + trailing)"
input bool   InpUseBreakeven  = true;
input double InpBreakevenAtr  = 0.03;    // OPT: BE trigger in ATR
input double InpBreakevenLock = 30;      // OPT: lock points
input bool   InpUseTrailing   = true;
input double InpTrailStartAtr = 1.5;     // OPT: profit ATR before trailing kicks in
input double InpTrailDistAtr  = 1.5;     // OPT: trailing distance from extreme in ATR
input double InpTrailStepPts  = 10;      // min points to move SL

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Signal"
input ENUM_TIMEFRAMES InpSignalTF = PERIOD_H1;
input bool   InpUseH4Gate = true;
input bool   InpAllowLong  = true;
input bool   InpAllowShort = true;

input group "Risk"
input double InpRiskPct = 1.0;           // OPT: base risk (scaled by vol head)
input double InpFixedLot = 0.20;
input int    InpMaxSpreadPoints = 0;
input double InpSlAtr = 2.0;
input double InpTpAtr = 8.0;             // wide TP: let trailing exit instead

input group "Management"
input ulong  InpMagic = 20271259;
input int    InpDeviation = 30;

#define N_FEATURES    12
#define ONNX_N_OUTPUTS 2
#define FEAT_LOOKBACK  360

CTrade trade;
COnnxModel model;
datetime lastBar = 0;
double g_atr = 0.0;
int hEma200H4 = INVALID_HANDLE;
int hAtr = INVALID_HANDLE;

bool IsAllowedSymbol()
{
   if(InpSymbolWhitelist == "") return true;
   string parts[];
   int n = StringSplit(InpSymbolWhitelist, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string s = parts[i];
      StringTrimLeft(s); StringTrimRight(s);
      if(s == "") continue;
      if(StringFind(_Symbol, s) >= 0) return true;
   }
   return false;
}

void EmaSeries(const double &x[], double &out[], const int period)
{
   int n = ArraySize(x);
   ArrayResize(out, n);
   double a = 2.0 / (period + 1.0);
   out[0] = x[0];
   for(int i = 1; i < n; i++) out[i] = a * x[i] + (1.0 - a) * out[i - 1];
}
void TrueRange(const double &h[], const double &l[], const double &c[], double &tr[])
{
   int n = ArraySize(c);
   ArrayResize(tr, n);
   double prev = c[0];
   for(int i = 0; i < n; i++)
   {
      tr[i] = MathMax(h[i] - l[i], MathMax(MathAbs(h[i] - prev), MathAbs(l[i] - prev)));
      prev = c[i];
   }
}
void Wilder(const double &x[], double &out[], const int period)
{
   int n = ArraySize(x);
   ArrayResize(out, n);
   out[0] = x[0];
   double a = 1.0 / period;
   for(int i = 1; i < n; i++) out[i] = out[i - 1] + a * (x[i] - out[i - 1]);
}
void RsiSeries(const double &c[], double &out[], const int period)
{
   int n = ArraySize(c);
   double diff[]; ArrayResize(diff, n);
   diff[0] = 0.0;
   for(int i = 1; i < n; i++) diff[i] = c[i] - c[i - 1];
   double gain[], loss[]; ArrayResize(gain, n); ArrayResize(loss, n);
   for(int i = 0; i < n; i++) { gain[i] = MathMax(diff[i], 0.0); loss[i] = MathMax(-diff[i], 0.0); }
   Wilder(gain, gain, period); Wilder(loss, loss, period);
   ArrayResize(out, n);
   for(int i = 0; i < n; i++)
   {
      double denom = gain[i] + loss[i];
      if(denom < 1e-12) { out[i] = 50.0; continue; }
      double rs = (loss[i] > 1e-12) ? gain[i] / loss[i] : 1.0;
      out[i] = 100.0 - 100.0 / (1.0 + rs);
   }
}
double Lag(const double &arr[], const int m, const int k) { return arr[m - k]; }

bool BuildFeatures(float &feats[])
{
   double h[], l[], c[];
   ArraySetAsSeries(h, false); ArraySetAsSeries(l, false); ArraySetAsSeries(c, false);
   if(CopyHigh(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, h)  != FEAT_LOOKBACK) return false;
   if(CopyLow(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, l)   != FEAT_LOOKBACK) return false;
   if(CopyClose(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, c) != FEAT_LOOKBACK) return false;

   double tr[], atr14[], atr50[], e20[], e50[], r14[];
   TrueRange(h, l, c, tr);
   Wilder(tr, atr14, 14); Wilder(tr, atr50, 50);
   EmaSeries(c, e20, 20); EmaSeries(c, e50, 50);
   RsiSeries(c, r14, 14);

   int m = FEAT_LOOKBACK - 1;
   double a = MathMax(atr14[m], 1e-9);
   double hh20 = 0.0, ll20 = DBL_MAX, hh50 = 0.0, ll50 = DBL_MAX;
   for(int i = m - 19; i <= m; i++) { hh20 = MathMax(hh20, h[i]); ll20 = MathMin(ll20, l[i]); }
   for(int i = m - 49; i <= m; i++) { hh50 = MathMax(hh50, h[i]); ll50 = MathMin(ll50, l[i]); }

   feats[0]  = (float)((c[m] - Lag(c, m, 1))  / a);
   feats[1]  = (float)((c[m] - Lag(c, m, 5))  / a);
   feats[2]  = (float)((c[m] - Lag(c, m, 20)) / a);
   feats[3]  = (float)((r14[m] - 50.0) / 50.0);
   feats[4]  = (float)((c[m] - e20[m]) / a);
   feats[5]  = (float)((c[m] - e50[m]) / a);
   feats[6]  = (float)((e20[m] - e50[m]) / a);
   feats[7]  = (float)((e20[m] - Lag(e20, m, 5)) / a);
   feats[8]  = (float)(atr14[m] / c[m] * 1000.0);
   feats[9]  = (float)(2.0 * (c[m] - ll20) / MathMax(hh20 - ll20, 1e-9) - 1.0);
   feats[10] = (float)(atr14[m] / MathMax(atr50[m], 1e-9) - 1.0);
   feats[11] = (float)(2.0 * (c[m] - ll50) / MathMax(hh50 - ll50, 1e-9) - 1.0);
   g_atr = atr14[m] / _Point;
   return true;
}

double AtrPoints()
{
   double v[1];
   if(CopyBuffer(hAtr, 0, 1, 1, v) != 1) return 0.0;
   return v[0] / _Point;
}

int H4Trend()
{
   if(!InpUseH4Gate) return 1;
   double ema[], cl[];
   ArraySetAsSeries(ema, false); ArraySetAsSeries(cl, false);
   if(CopyBuffer(hEma200H4, 0, 1, 2, ema) != 2) return 0;
   if(CopyClose(_Symbol, PERIOD_H4, 1, 1, cl) != 1) return 0;
   if(cl[0] > ema[1] && ema[1] > ema[0]) return 1;
   if(cl[0] < ema[0] && ema[0] < ema[1]) return -1;
   return 0;
}

// Hybrid exit: breakeven first (lock the win-rate core), then trailing stop
// once profit passes trailStart ATR, so winners RUN instead of being cut early.
void ManagePositions()
{
   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;
   double beTrigger = atrPts * InpBreakevenAtr;
   double trailStart = atrPts * InpTrailStartAtr;
   double trailDist = atrPts * InpTrailDistAtr;
   CPositionInfo pos;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;
      double sl = pos.StopLoss();
      double entry = pos.PriceOpen();
      double newSL = sl;

      if(pos.Type() == POSITION_TYPE_BUY)
      {
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double profitPts = (bid - entry) / _Point;
         // stage 1: breakeven lock
         if(InpUseBreakeven && profitPts >= beTrigger)
         {
            double beSL = entry + InpBreakevenLock * _Point;
            if(beSL > newSL) newSL = beSL;
         }
         // stage 2: ATR trailing from bid (highest bid seen approximated by bid)
         if(InpUseTrailing && profitPts >= trailStart)
         {
            double tSL = bid - trailDist;
            if(tSL > newSL + InpTrailStepPts * _Point) newSL = tSL;
         }
         if(newSL <= sl) continue;
      }
      else if(pos.Type() == POSITION_TYPE_SELL)
      {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double profitPts = (entry - ask) / _Point;
         if(InpUseBreakeven && profitPts >= beTrigger)
         {
            double beSL = entry - InpBreakevenLock * _Point;
            if(newSL == 0.0 || beSL < newSL) newSL = beSL;
         }
         if(InpUseTrailing && profitPts >= trailStart)
         {
            double tSL = ask + trailDist;
            if(newSL == 0.0 || tSL < newSL - InpTrailStepPts * _Point) newSL = tSL;
         }
         if(newSL != 0.0 && newSL >= sl && sl != 0.0) continue;
      }
      else continue;
      bool ok = trade.PositionModify(pos.Ticket(), newSL, 0.0);
      if(!ok) Print("N10 exit modify failed ticket=", pos.Ticket(), " err=", GetLastError());
   }
}

int OnInit()
{
   if(!IsAllowedSymbol()) { Print("EA2027-N10: symbol '", _Symbol, "' not allowed"); return INIT_FAILED; }
   if(InpBuyProb <= 0.5 || InpBuyProb >= 1.0 || InpSellProb >= 0.5 || InpSellProb <= 0.0 ||
      InpBuyProb <= InpSellProb || InpVolRef <= 0.0 || InpSlAtr <= 0.0 || InpTpAtr <= 0.0)
      return INIT_PARAMETERS_INCORRECT;

   bool loaded = InpUseEmbedded ? model.LoadFromBuffer(gOnnxModelBytesN10) : model.Load(InpModelFile);
   if(!loaded) return INIT_FAILED;
   long ishape[2] = { 1, N_FEATURES };
   long oshape[2] = { 1, ONNX_N_OUTPUTS };
   if(!model.SetInputShape(0, ishape) || !model.SetOutputShape(0, oshape)) return INIT_FAILED;

   hAtr = iATR(_Symbol, InpSignalTF, 14);
   if(hAtr == INVALID_HANDLE) return INIT_FAILED;
   if(InpUseH4Gate)
   {
      hEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
      if(hEma200H4 == INVALID_HANDLE) return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("EA2027-N10 OnnxMultiTask (slot 10) ready: buy>", InpBuyProb, " sell<", InpSellProb,
         " volSizing=", InpUseVolSizing, " volRef=", InpVolRef,
         " trail=", InpTrailStartAtr, "/", InpTrailDistAtr, " h4Gate=", InpUseH4Gate);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   model.Release();
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hEma200H4 != INVALID_HANDLE) IndicatorRelease(hEma200H4);
}

void OnTick()
{
   ManagePositions();
   if(!EA_IsNewBar(_Symbol, InpSignalTF, lastBar)) return;
   if(InpMaxSpreadPoints > 0 && EA_SpreadPoints(_Symbol) > InpMaxSpreadPoints) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;

   float feats[], mt[];
   ArrayResize(feats, N_FEATURES); ArrayResize(mt, ONNX_N_OUTPUTS);
   if(!BuildFeatures(feats)) return;
   if(!model.Predict(feats, mt)) return;

   double pUp = mt[0];
   double volHat = mt[1];

   int trend = H4Trend();
   if(trend == 0) return;
   bool wantLong  = (pUp > InpBuyProb && trend > 0 && InpAllowLong);
   bool wantShort = (pUp < InpSellProb && trend < 0 && InpAllowShort);
   if(!wantLong && !wantShort) return;

   // Volatility-targeted sizing: vol hat high -> smaller lot; low -> bigger.
   double volMult = 1.0;
   if(InpUseVolSizing)
   {
      volMult = InpVolRef / MathMax(volHat, 1e-3);
      if(volMult < InpVolLotMin) volMult = InpVolLotMin;
      if(volMult > InpVolLotMax) volMult = InpVolLotMax;
   }

   double risk = InpRiskPct * volMult;
   double lot = (risk > 0.0)
      ? EA_LotFromRisk(_Symbol, risk, g_atr * InpSlAtr)
      : InpFixedLot * volMult;
   if(lot <= 0.0) return;

   double slPts = g_atr * InpSlAtr;
   double tpPts = g_atr * InpTpAtr;
   double price, sl, tp;
   if(wantLong)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      sl = price - slPts * _Point; tp = price + tpPts * _Point;
      trade.Buy(lot, _Symbol, price, sl, tp, "N10 MT up");
   }
   else
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      sl = price + slPts * _Point; tp = price - tpPts * _Point;
      trade.Sell(lot, _Symbol, price, sl, tp, "N10 MT down");
   }
}
