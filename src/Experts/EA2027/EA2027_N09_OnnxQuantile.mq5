//+------------------------------------------------------------------+
//| EA2027-N09 OnnxQuantile (ONNX slot 9 / quantile regression)        |
//| Serial: EA2027-N09 | Version: 1.00                                |
//| NEW PARADIGM: model outputs the FULL RETURN DISTRIBUTION as 5      |
//| quantiles [q10,q25,q50,q75,q90] (in ATR units). The EA reads:      |
//|   - direction from q50 (median forward return)                    |
//|   - uncertainty from distribution width q90-q10 (wide = skip)     |
//|   - ADAPTIVE SL/TP from downside (q50-q10) and upside (q90-q50),   |
//|     so risk/reward is set per-trade by the model, not fixed ATR.  |
//| Plus the proven N07/N08 staged breakeven engine + H4 trend gate.  |
//| 12 features reproduced bit-for-bit from onnx_train_n09.py.        |
//| This is an ENVIRONMENT demo (slot 9), not a production signal.    |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>
#include <EA2027/OnnxModel.mqh>
#include <EA2027/OnnxModelDataN09.mqh>

input group "ONNX Model (slot 9 - quantile)"
input bool   InpUseEmbedded = true;
input string InpModelFile = "EA2027_N09.onnx";
input double InpMinQ50     = 0.08;       // OPT: min |q50| (ATR units) to trade
input double InpMaxWidth   = 2.00;       // OPT: skip if (q90-q10) above this

input group "Adaptive risk (from quantiles)"
input double InpSlScale    = 1.0;        // OPT: SL = (q50-q10)*ATR*scale
input double InpTpScale    = 1.0;        // OPT: TP = (q90-q50)*ATR*scale
input double InpMinSlAtr   = 0.5;        // floor for downside stop (ATR)
input double InpMinTpAtr   = 0.5;        // floor for upside target (ATR)

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Signal"
input ENUM_TIMEFRAMES InpSignalTF = PERIOD_H1;
input bool   InpUseH4Gate = true;
input bool   InpAllowLong  = true;
input bool   InpAllowShort = true;

input group "Breakeven engine (win-rate core)"
input bool   InpUseBreakeven    = true;
input double InpBreakevenAtr    = 0.03;   // OPT: profit trigger in ATR
input double InpBreakevenLock   = 30;     // OPT: lock points above/below entry

input group "Risk"
input double InpRiskPct = 0.5;
input double InpFixedLot = 0.20;
input int    InpMaxSpreadPoints = 0;

input group "Management"
input ulong  InpMagic = 20271258;
input int    InpDeviation = 30;

#define N_FEATURES    12
#define ONNX_N_OUTPUTS 5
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

// Staged breakeven engine - the high-win-rate core (G18/N07/N08 style).
void ManagePositions()
{
   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;
   double beTrigger = atrPts * InpBreakevenAtr;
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
         if(InpUseBreakeven && profitPts >= beTrigger)
         {
            double beSL = entry + InpBreakevenLock * _Point;
            if(beSL > newSL) newSL = beSL;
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
         if(newSL != 0.0 && newSL >= sl && sl != 0.0) continue;
      }
      else continue;
      bool ok = trade.PositionModify(pos.Ticket(), newSL, 0.0);
      if(!ok) Print("N09 BE modify failed ticket=", pos.Ticket(), " err=", GetLastError());
   }
}

int OnInit()
{
   if(!IsAllowedSymbol()) { Print("EA2027-N09: symbol '", _Symbol, "' not allowed"); return INIT_FAILED; }
   if(InpMinQ50 <= 0.0 || InpMaxWidth <= 0.0 || InpSlScale <= 0.0 || InpTpScale <= 0.0 ||
      InpBreakevenAtr <= 0.0 || InpRiskPct < 0.0)
      return INIT_PARAMETERS_INCORRECT;

   bool loaded = InpUseEmbedded ? model.LoadFromBuffer(gOnnxModelBytesN09) : model.Load(InpModelFile);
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
   Print("EA2027-N09 OnnxQuantile (slot 9) ready: minQ50=", InpMinQ50,
         " maxWidth=", InpMaxWidth, " slScale=", InpSlScale, "/tpScale=", InpTpScale,
         " be=", InpBreakevenAtr, "/", InpBreakevenLock, " h4Gate=", InpUseH4Gate);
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

   float feats[], q[];
   ArrayResize(feats, N_FEATURES); ArrayResize(q, ONNX_N_OUTPUTS);
   if(!BuildFeatures(feats)) return;
   if(!model.Predict(feats, q)) return;

   // q = [q10,q25,q50,q75,q90], all in forward-return / ATR units.
   double q10 = q[0], q50 = q[2], q90 = q[4];
   double width = q90 - q10;
   if(width > InpMaxWidth) return;          // wide distribution -> uncertain, skip

   int trend = H4Trend();
   if(trend == 0) return;

   bool wantLong  = (q50 > InpMinQ50 && trend > 0 && InpAllowLong);
   bool wantShort = (q50 < -InpMinQ50 && trend < 0 && InpAllowShort);
   if(!wantLong && !wantShort) return;

   // Adaptive SL/TP from the distribution: downside q50-q10, upside q90-q50.
   double downAtr = MathMax(q50 - q10, InpMinSlAtr);
   double upAtr   = MathMax(q90 - q50, InpMinTpAtr);
   double slAtr = downAtr * InpSlScale;
   double tpAtr = upAtr * InpTpScale;
   // floor to avoid degenerate stops
   if(slAtr < InpMinSlAtr) slAtr = InpMinSlAtr;
   if(tpAtr < InpMinTpAtr) tpAtr = InpMinTpAtr;

   double lot = (InpRiskPct > 0.0)
      ? EA_LotFromRisk(_Symbol, InpRiskPct, g_atr * slAtr)
      : InpFixedLot;
   if(lot <= 0.0) return;

   double slPts = g_atr * slAtr;
   double tpPts = g_atr * tpAtr;
   double price, sl, tp;
   if(wantLong)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      sl = price - slPts * _Point; tp = price + tpPts * _Point;
      trade.Buy(lot, _Symbol, price, sl, tp, "N09 Quantile up");
   }
   else
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      sl = price + slPts * _Point; tp = price - tpPts * _Point;
      trade.Sell(lot, _Symbol, price, sl, tp, "N09 Quantile down");
   }
}
