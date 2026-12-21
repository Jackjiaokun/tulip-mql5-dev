//+------------------------------------------------------------------+
//| EA2027-N02 OnnxRegression (ONNX slot 2 / regressor)               |
//| Serial: EA2027-N02 | Version: 1.00                                |
//| Loads a native regression .onnx via MQL5 OnnxRun. The model outputs|
//| tanh(forward-return/ATR/2) in [-1,1]; trades fire when the score   |
//| passes a threshold AND the H4 EMA200 trend gate agrees.            |
//| 12 features reproduced bit-for-bit from onnx_train_n02.py.         |
//| This is an ENVIRONMENT demo (slot 2), not a production signal.     |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>
#include <EA2027/OnnxModel.mqh>
#include <EA2027/OnnxModelDataN02.mqh>

input group "ONNX Model (slot 2)"
input bool   InpUseEmbedded = true;              // load model from compiled-in buffer (tester-safe)
input string InpModelFile = "EA2027_N02.onnx";   // fallback .onnx file in MQL5\Files
input double InpMinScore  = 0.25;                // min |score| to trade

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Signal"
input ENUM_TIMEFRAMES InpSignalTF = PERIOD_H1;   // must match training timeframe
input bool   InpUseH4Gate = true;                // require H4 EMA200 trend agreement
input bool   InpAllowLong  = true;
input bool   InpAllowShort = true;               // shorts only in clear H4 downtrend

input group "Risk"
input double InpSlAtr   = 2.0;
input double InpTpAtr   = 3.0;
input double InpRiskPct = 1.0;
input double InpFixedLot = 0.20;
input int    InpMaxSpreadPoints = 0;

input group "Management"
input ulong  InpMagic = 20271251;
input int    InpDeviation = 30;

#define ONNX_N_INPUTS   12
#define ONNX_N_OUTPUTS  1
#define FEAT_LOOKBACK   360

CTrade trade;
COnnxModel model;
datetime lastBar = 0;
double g_atr = 0.0;
int hEma200H4 = INVALID_HANDLE;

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

double LagAt(const double &arr[], const int m, const int k)
{
   return arr[m - k];
}

// Build the 12 features for the latest CLOSED bar; set g_atr in points.
bool BuildFeatures(float &feats[])
{
   double h[], l[], c[];
   ArraySetAsSeries(h, false);
   ArraySetAsSeries(l, false);
   ArraySetAsSeries(c, false);
   if(CopyHigh(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, h)  != FEAT_LOOKBACK) return false;
   if(CopyLow(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, l)   != FEAT_LOOKBACK) return false;
   if(CopyClose(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, c) != FEAT_LOOKBACK) return false;

   double tr[], atr14[], atr50[], e20[], e50[], r14[];
   TrueRange(h, l, c, tr);
   Wilder(tr, atr14, 14);
   Wilder(tr, atr50, 50);
   EmaSeries(c, e20, 20);
   EmaSeries(c, e50, 50);
   RsiSeries(c, r14, 14);

   int m = FEAT_LOOKBACK - 1;
   double a = MathMax(atr14[m], 1e-9);
   double pos20v, pos50v;
   // Python pos uses CLOSE relative to the HH/LL channel.
   double hh20 = 0.0, ll20 = DBL_MAX, hh50 = 0.0, ll50 = DBL_MAX;
   for(int i = m - 19; i <= m; i++) { hh20 = MathMax(hh20, h[i]); ll20 = MathMin(ll20, l[i]); }
   for(int i = m - 49; i <= m; i++) { hh50 = MathMax(hh50, h[i]); ll50 = MathMin(ll50, l[i]); }
   pos20v = 2.0 * (c[m] - ll20) / MathMax(hh20 - ll20, 1e-9) - 1.0;
   pos50v = 2.0 * (c[m] - ll50) / MathMax(hh50 - ll50, 1e-9) - 1.0;

   feats[0]  = (float)((c[m] - LagAt(c, m, 3))  / a);
   feats[1]  = (float)((c[m] - LagAt(c, m, 10)) / a);
   feats[2]  = (float)((c[m] - LagAt(c, m, 20)) / a);
   feats[3]  = (float)((r14[m] - 50.0) / 50.0);
   feats[4]  = (float)((c[m] - e20[m]) / a);
   feats[5]  = (float)((c[m] - e50[m]) / a);
   feats[6]  = (float)((e20[m] - e50[m]) / a);
   feats[7]  = (float)((e20[m] - LagAt(e20, m, 5)) / a);
   feats[8]  = (float)(atr14[m] / c[m] * 1000.0);
   feats[9]  = (float)pos20v;
   feats[10] = (float)(atr14[m] / MathMax(atr50[m], 1e-9) - 1.0);
   feats[11] = (float)pos50v;
   g_atr = atr14[m] / _Point;
   return true;
}

// H4 trend gate: +1 up, -1 down, 0 neutral. Uses CLOSED H4 bars.
int H4Trend()
{
   if(!InpUseH4Gate) return 1;
   double ema[], cl[];
   ArraySetAsSeries(ema, false);
   ArraySetAsSeries(cl, false);
   if(CopyBuffer(hEma200H4, 0, 1, 2, ema) != 2) return 0;
   if(CopyClose(_Symbol, PERIOD_H4, 1, 1, cl) != 1) return 0;
   if(cl[0] > ema[1] && ema[1] > ema[0]) return 1;   // price above rising EMA200
   if(cl[0] < ema[0] && ema[0] < ema[1]) return -1;   // price below falling EMA200
   return 0;
}

//+------------------------------------------------------------------+
int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-N02: symbol '", _Symbol, "' not allowed");
      return INIT_FAILED;
   }
   if(InpMinScore <= 0.0 || InpMinScore >= 1.0 || InpSlAtr <= 0.0 || InpTpAtr <= 0.0)
      return INIT_PARAMETERS_INCORRECT;

   bool loaded = InpUseEmbedded ? model.LoadFromBuffer(gOnnxModelBytesN02) : model.Load(InpModelFile);
   if(!loaded)
      return INIT_FAILED;
   long ishape[2] = { 1, ONNX_N_INPUTS };
   long oshape[2] = { 1, ONNX_N_OUTPUTS };
   if(!model.SetInputShape(0, ishape) || !model.SetOutputShape(0, oshape))
      return INIT_FAILED;

   if(InpUseH4Gate)
   {
      hEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
      if(hEma200H4 == INVALID_HANDLE)
      {
         Print("EA2027-N02: failed to create H4 EMA200 handle");
         return INIT_FAILED;
      }
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("EA2027-N02 OnnxRegression (slot 2) ready: minScore=", InpMinScore, " h4Gate=", InpUseH4Gate);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   model.Release();
   if(hEma200H4 != INVALID_HANDLE) IndicatorRelease(hEma200H4);
}

//+------------------------------------------------------------------+
void OnTick()
{
   if(!EA_IsNewBar(_Symbol, InpSignalTF, lastBar)) return;
   if(InpMaxSpreadPoints > 0 && EA_SpreadPoints(_Symbol) > InpMaxSpreadPoints) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;

   float feats[], score[];
   ArrayResize(feats, ONNX_N_INPUTS);
   ArrayResize(score, ONNX_N_OUTPUTS);
   if(!BuildFeatures(feats)) return;
   if(!model.Predict(feats, score)) return;

   int trend = H4Trend();
   if(trend == 0) return;

   double lot = (InpRiskPct > 0.0)
      ? EA_LotFromRisk(_Symbol, InpRiskPct, g_atr * InpSlAtr)
      : InpFixedLot;
   if(lot <= 0.0) return;

   double slPts = g_atr * InpSlAtr;
   double tpPts = g_atr * InpTpAtr;
   double price, sl, tp;

   if(score[0] > InpMinScore && trend > 0 && InpAllowLong)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      sl = price - slPts * _Point;
      tp = price + tpPts * _Point;
      trade.Buy(lot, _Symbol, price, sl, tp, "N02 ONNX regress up");
   }
   else if(score[0] < -InpMinScore && trend < 0 && InpAllowShort)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      sl = price + slPts * _Point;
      tp = price - tpPts * _Point;
      trade.Sell(lot, _Symbol, price, sl, tp, "N02 ONNX regress down");
   }
}
