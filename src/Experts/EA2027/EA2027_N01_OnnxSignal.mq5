//+------------------------------------------------------------------+
//| EA2027-N01 OnnxSignal (ONNX environment demo)                     |
//| Serial: EA2027-N01 | Version: 1.00                                |
//| Loads a native .onnx model via MQL5 OnnxRun and trades its         |
//| 3-class direction output (down/flat/up). Features are reproduced   |
//| bit-for-bit from scripts\onnx_train.py (same recursion, 350-bar    |
//| lookback so EMA/ATR/RSI seeds converge identically).               |
//| This is an ENVIRONMENT smoke/demo EA, not a production signal.     |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>
#include <EA2027/OnnxModel.mqh>
#include <EA2027/OnnxModelData.mqh>

input group "ONNX Model"
input bool   InpUseEmbedded = true;              // load model from compiled-in buffer (tester-safe)
input string InpModelFile = "EA2027_N01.onnx";   // fallback .onnx file in MQL5\Files
input double InpMinProb   = 0.55;                // min softmax probability to trade

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Signal"
input ENUM_TIMEFRAMES InpSignalTF = PERIOD_H1;   // must match training timeframe
input bool   InpAllowLong  = true;
input bool   InpAllowShort = false;

input group "Risk"
input double InpSlAtr   = 2.0;
input double InpTpAtr   = 3.0;
input double InpRiskPct = 1.0;
input double InpFixedLot = 0.20;
input int    InpMaxSpreadPoints = 0;             // 0 = disabled

input group "Management"
input ulong  InpMagic = 20271250;
input int    InpDeviation = 30;

#define ONNX_N_INPUTS   8
#define ONNX_N_OUTPUTS  3
#define FEAT_LOOKBACK   350

CTrade trade;
COnnxModel model;
datetime lastBar = 0;
double g_atr = 0.0;

//+------------------------------------------------------------------+
bool IsAllowedSymbol()
{
   if(InpSymbolWhitelist == "") return true;
   string parts[];
   int n = StringSplit(InpSymbolWhitelist, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string s = parts[i];
      StringTrimLeft(s);
      StringTrimRight(s);
      if(s == "") continue;
      if(StringFind(_Symbol, s) >= 0) return true;
   }
   return false;
}

//+------------------------------------------------------------------+
// Recursive helpers - identical math to onnx_train.py. Arrays are
// time-ordered (index 0 = oldest), seeded at index 0; FEAT_LOOKBACK
// bars guarantee convergence to the Python full-history values.
//+------------------------------------------------------------------+
void EmaSeries(const double &x[], double &out[], const int period)
{
   int n = ArraySize(x);
   ArrayResize(out, n);
   double a = 2.0 / (period + 1.0);
   out[0] = x[0];
   for(int i = 1; i < n; i++)
      out[i] = a * x[i] + (1.0 - a) * out[i - 1];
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
   for(int i = 1; i < n; i++)
      out[i] = out[i - 1] + a * (x[i] - out[i - 1]);
}

void RsiSeries(const double &c[], double &out[], const int period)
{
   int n = ArraySize(c);
   double diff[];
   ArrayResize(diff, n);
   diff[0] = 0.0;
   for(int i = 1; i < n; i++) diff[i] = c[i] - c[i - 1];
   double gain[], loss[];
   ArrayResize(gain, n);
   ArrayResize(loss, n);
   for(int i = 0; i < n; i++) { gain[i] = MathMax(diff[i], 0.0); loss[i] = MathMax(-diff[i], 0.0); }
   Wilder(gain, gain, period);
   Wilder(loss, loss, period);
   ArrayResize(out, n);
   for(int i = 0; i < n; i++)
   {
      double denom = gain[i] + loss[i];
      if(denom < 1e-12) { out[i] = 50.0; continue; }
      double rs = (loss[i] > 1e-12) ? gain[i] / loss[i] : 1.0;
      out[i] = 100.0 - 100.0 / (1.0 + rs);
   }
}

//+------------------------------------------------------------------+
// Build the 8 features for the latest CLOSED bar. Returns false if
// history is insufficient. g_atr is set for trade management.
//+------------------------------------------------------------------+
bool BuildFeatures(float &feats[])
{
   double h[], l[], c[];
   ArraySetAsSeries(h, false);
   ArraySetAsSeries(l, false);
   ArraySetAsSeries(c, false);
   int got = CopyHigh(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, h);
   if(got != FEAT_LOOKBACK) return false;
   if(CopyLow(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, l)  != FEAT_LOOKBACK) return false;
   if(CopyClose(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, c) != FEAT_LOOKBACK) return false;

   double tr[], atr[], e20[], r14[];
   TrueRange(h, l, c, tr);
   Wilder(tr, atr, 14);
   EmaSeries(c, e20, 20);
   RsiSeries(c, r14, 14);

   int m = FEAT_LOOKBACK - 1;               // latest closed bar
   double a = MathMax(atr[m], 1e-9);
   double hh = 0.0, ll = DBL_MAX;
   for(int i = m - 19; i <= m; i++) { hh = MathMax(hh, h[i]); ll = MathMin(ll, l[i]); }
   double span = MathMax(hh - ll, 1e-9);

   feats[0] = (float)((c[m] - c[m-1])  / a);
   feats[1] = (float)((c[m] - c[m-5])  / a);
   feats[2] = (float)((c[m] - c[m-20]) / a);
   feats[3] = (float)((r14[m] - 50.0) / 50.0);
   feats[4] = (float)((c[m] - e20[m])  / a);
   feats[5] = (float)((e20[m] - e20[m-5]) / a);
   feats[6] = (float)(atr[m] / c[m] * 1000.0);
   feats[7] = (float)(2.0 * (c[m] - ll) / span - 1.0);
   g_atr = atr[m] / _Point;                  // ATR in points
   return true;
}

//+------------------------------------------------------------------+
void Softmax(const float &logits[], double &probs[])
{
   double mx = logits[0];
   for(int i = 1; i < ONNX_N_OUTPUTS; i++) mx = MathMax(mx, logits[i]);
   double sum = 0.0;
   for(int i = 0; i < ONNX_N_OUTPUTS; i++) { probs[i] = MathExp(logits[i] - mx); sum += probs[i]; }
   for(int i = 0; i < ONNX_N_OUTPUTS; i++) probs[i] /= sum;
}

//+------------------------------------------------------------------+
int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-N01: symbol '", _Symbol, "' not allowed");
      return INIT_FAILED;
   }
   if(InpMinProb < 0.33 || InpMinProb > 1.0 || InpSlAtr <= 0.0 || InpTpAtr <= 0.0)
      return INIT_PARAMETERS_INCORRECT;

   bool loaded = InpUseEmbedded
      ? model.LoadFromBuffer(gOnnxModelBytes)
      : model.Load(InpModelFile);
   if(!loaded)
      return INIT_FAILED;
   long ishape[2] = { 1, ONNX_N_INPUTS };
   long oshape[2] = { 1, ONNX_N_OUTPUTS };
   if(!model.SetInputShape(0, ishape) || !model.SetOutputShape(0, oshape))
      return INIT_FAILED;

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("EA2027-N01 OnnxSignal ready: model=", InpModelFile, " minProb=", InpMinProb);
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   model.Release();
}

//+------------------------------------------------------------------+
void OnTick()
{
   if(!EA_IsNewBar(_Symbol, InpSignalTF, lastBar)) return;
   if(InpMaxSpreadPoints > 0 && EA_SpreadPoints(_Symbol) > InpMaxSpreadPoints) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;

   float feats[], logits[];
   ArrayResize(feats, ONNX_N_INPUTS);
   ArrayResize(logits, ONNX_N_OUTPUTS);
   if(!BuildFeatures(feats)) return;

   if(!model.Predict(feats, logits)) return;
   double probs[];
   ArrayResize(probs, ONNX_N_OUTPUTS);
   Softmax(logits, probs);

   int cls = 0;
   for(int i = 1; i < ONNX_N_OUTPUTS; i++) if(probs[i] > probs[cls]) cls = i;
   if(probs[cls] < InpMinProb) return;

   double lot = (InpRiskPct > 0.0)
      ? EA_LotFromRisk(_Symbol, InpRiskPct, g_atr * InpSlAtr)
      : InpFixedLot;
   if(lot <= 0.0) return;

   double slPts = g_atr * InpSlAtr;
   double tpPts = g_atr * InpTpAtr;
   double price, sl, tp;
   if(cls == 2 && InpAllowLong)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      sl = price - slPts * _Point;
      tp = price + tpPts * _Point;
      trade.Buy(lot, _Symbol, price, sl, tp, "N01 ONNX up");
   }
   else if(cls == 0 && InpAllowShort)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      sl = price + slPts * _Point;
      tp = price - tpPts * _Point;
      trade.Sell(lot, _Symbol, price, sl, tp, "N01 ONNX down");
   }
}
