//+------------------------------------------------------------------+
//| EA2027-I07 OnnxSignalBoard                                        |
//| Serial: EA2027-I07 | Version: 1.00                                |
//| Native MT5 ONNX indicator. A 10-8-1 MLP is trained by             |
//| scripts/onnx_train_i07.py on RTX 2080 Ti, exported to ONNX opset12,|
//| and embedded as bytes in <EA2027/I07ModelData.mqh>. MetaTrader    |
//| runs it with OnnxRun - no Python and no external file at runtime.  |
//| Drawing: score line, |score| confidence histogram, arrows.         |
//| Recommended chart: H1. Signals are taken from CLOSED bars only.    |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict
#property indicator_separate_window
#property indicator_buffers 5
#property indicator_plots   4

#include <EA2027/OnnxModel.mqh>
#include <EA2027/I07ModelData.mqh>

#define ONNX_N_INPUTS  10
#define ONNX_N_OUTPUTS 1
#define FEAT_LOOKBACK  350

input group "ONNX Model"
input bool   InpUseEmbedded = true;              // load model from compiled-in bytes
input string InpModelFile   = "EA2027_I07.onnx";// fallback file in MQL5\Files
input double InpThreshold   = I07_THRESHOLD;     // |score| needed for a signal
input int    InpHistoryBars = 300;               // score history to draw

input group "Filters"
input bool   InpUseH4Filter = true;              // long above H4 EMA200, short below

input group "Display"
input bool   InpShowScore = true;
input bool   InpShowArrows = true;
input bool   InpShowDashboard = true;
input bool   InpAlerts = false;
input color  InpBullColor = clrTomato;
input color  InpBearColor = clrSeaGreen;
input color  InpNeutralColor = clrSilver;

//+------------------------------------------------------------------+
double bufScore[], bufConf[], bufConfColor[], bufBuy[], bufSell[];
COnnxModel onnxModel;
int hAdx = INVALID_HANDLE;
datetime gLastInferBar = 0;
double gLastScore = 0.0;
int    gLastSignal = 0;
datetime gDashBar = 0, gLastAlertTime = 0;

datetime gH4T[]; double gH4E[], gH4Dir[]; int gH4N = 0;
datetime gLastH4Build = 0;
int    gShI[], gSlI[], gOrderType[];
double gShP[], gSlP[];
int    gShN = 0, gSlN = 0;

//+------------------------------------------------------------------+
double TanhFast(double v)
{
   if(v > 10.0) return 1.0;
   if(v < -10.0) return -1.0;
   double e = MathExp(2.0 * v);
   return (e - 1.0) / (e + 1.0);
}

//+------------------------------------------------------------------+
void EmaSeries(const double &x[], double &out[], const int period)
{
   int n = ArraySize(x);
   ArrayResize(out, n);
   double a = 2.0 / (period + 1.0);
   out[0] = x[0];
   for(int i = 1; i < n; i++) out[i] = a * x[i] + (1.0 - a) * out[i-1];
}

//+------------------------------------------------------------------+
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

//+------------------------------------------------------------------+
int FindLastLe(const datetime &arr[], int n, datetime t)
{
   int lo = 0, hi = n - 1, res = -1;
   while(lo <= hi)
   {
      int mid = (lo + hi) / 2;
      if(arr[mid] <= t) { res = mid; lo = mid + 1; }
      else hi = mid - 1;
   }
   return res;
}

//+------------------------------------------------------------------+
void BuildH4()
{
   datetime probe[1];
   if(CopyTime(_Symbol, PERIOD_H4, 0, 1, probe) != 1) return;
   if(probe[0] == gLastH4Build && gH4N > 0) return;
   gLastH4Build = probe[0];
   datetime t[]; double c[];
   int n = CopyTime(_Symbol, PERIOD_H4, 0, 0, t);
   if(n < 250 || CopyClose(_Symbol, PERIOD_H4, 0, 0, c) != n) return;
   ArraySetAsSeries(t, false); ArraySetAsSeries(c, false);
   ArrayResize(gH4T, n); ArrayResize(gH4E, n); ArrayResize(gH4Dir, n);
   double a = 2.0 / 201.0;
   for(int i = 0; i < n; i++)
   {
      gH4T[i] = t[i];
      if(i == 0) gH4E[i] = c[0];
      else gH4E[i] = a * c[i] + (1.0 - a) * gH4E[i-1];
      gH4Dir[i] = (c[i] > gH4E[i]) ? 1.0 : -1.0;
   }
   gH4N = n;
}

//+------------------------------------------------------------------+
void AddStructPoint(int type, int idx, double price)
{
   int ordN = ArraySize(gOrderType);
   if(ordN > 0 && gOrderType[ordN-1] == type)
   {
      if(type == 1)
      {
         if(price <= gShP[gShN-1]) return;
         gShP[gShN-1] = price; gShI[gShN-1] = idx;
      }
      else
      {
         if(price >= gSlP[gSlN-1]) return;
         gSlP[gSlN-1] = price; gSlI[gSlN-1] = idx;
      }
      return;
   }
   if(type == 1)
   {
      ArrayResize(gShI, gShN+1); ArrayResize(gShP, gShN+1);
      gShI[gShN] = idx; gShP[gShN] = price; gShN++;
   }
   else
   {
      ArrayResize(gSlI, gSlN+1); ArrayResize(gSlP, gSlN+1);
      gSlI[gSlN] = idx; gSlP[gSlN] = price; gSlN++;
   }
   ArrayResize(gOrderType, ordN+1);
   gOrderType[ordN] = type;
}

//+------------------------------------------------------------------+
void BuildStructure(const double &h[], const double &l[], int n, double &structState[])
{
   ArrayResize(gShI, 0); ArrayResize(gShP, 0); gShN = 0;
   ArrayResize(gSlI, 0); ArrayResize(gSlP, 0); gSlN = 0;
   ArrayResize(gOrderType, 0);
   ArrayResize(structState, n);
   for(int i = 0; i < n; i++) structState[i] = 50.0;
   for(int i = 3; i < n - 5; i++)
   {
      bool isHi = true, isLo = true;
      for(int j = i - 3; j <= i + 3; j++)
      {
         if(j == i) continue;
         if(h[j] >= h[i]) isHi = false;
         if(l[j] <= l[i]) isLo = false;
         if(!isHi && !isLo) break;
      }
      if(h[i] - l[i] < 20.0 * _Point) continue;
      if(isHi) AddStructPoint(1, i, h[i]);
      else if(isLo) AddStructPoint(-1, i, l[i]);
   }
   int ph = 0, pl = 0;
   for(int b = 0; b < n; b++)
   {
      while(ph < gShN && gShI[ph] + 3 <= b) ph++;
      while(pl < gSlN && gSlI[pl] + 3 <= b) pl++;
      if(ph >= 2 && pl >= 2)
      {
         if(gShP[ph-1] > gShP[ph-2] && gSlP[pl-1] > gSlP[pl-2]) structState[b] = 100.0;
         else if(gShP[ph-1] < gShP[ph-2] && gSlP[pl-1] < gSlP[pl-2]) structState[b] = 0.0;
      }
   }
}

//+------------------------------------------------------------------+
void SetLabel(int row, string text, color clr)
{
   string name = "EA2027_I07_L" + IntegerToString(row);
   if(ObjectFind(0, name) < 0) ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 14);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 18 + row * 16);
   ObjectSetString(0, name, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

//+------------------------------------------------------------------+
void UpdateDashboard(datetime t)
{
   if(!InpShowDashboard || t == gDashBar) return;
   gDashBar = t;
   string sigText = "NONE";
   color sigColor = InpNeutralColor;
   if(gLastSignal > 0) { sigText = "BUY"; sigColor = InpBullColor; }
   else if(gLastSignal < 0) { sigText = "SELL"; sigColor = InpBearColor; }
   SetLabel(0, "EA2027-I07  ONNX SIGNAL BOARD", InpNeutralColor);
   SetLabel(1, "MODEL   : " + (InpUseEmbedded ? "embedded ONNX bytes" : InpModelFile), InpNeutralColor);
   SetLabel(2, "SCORE   : " + DoubleToString(gLastScore, 4), (gLastScore >= 0 ? InpBullColor : InpBearColor));
   SetLabel(3, "OOS     : corr " + DoubleToString(I07_TEST_CORR, 4) + " acc " + DoubleToString(I07_TEST_ACC, 4), InpNeutralColor);
   SetLabel(4, "OOS PF  : " + DoubleToString(I07_TEST_PF, 3) + " sharpe " + DoubleToString(I07_TEST_SHARPE, 4), InpNeutralColor);
   SetLabel(5, "THRESH  : " + DoubleToString(InpThreshold, 2), InpNeutralColor);
   SetLabel(6, "FILTER  : H4 EMA200 " + (InpUseH4Filter ? "ON" : "OFF"), InpNeutralColor);
   SetLabel(7, "SIGNAL  : " + sigText, sigColor);
   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnInit()
{
   if(InpThreshold <= 0.0 || InpThreshold >= 1.0 || InpHistoryBars < 1 || InpHistoryBars > 1000)
      return INIT_PARAMETERS_INCORRECT;
   bool loaded = InpUseEmbedded ? onnxModel.LoadFromBuffer(gI07ModelBytes) : onnxModel.Load(InpModelFile);
   if(!loaded) return INIT_FAILED;
   long ishape[2] = { 1, ONNX_N_INPUTS };
   long oshape[2] = { 1, ONNX_N_OUTPUTS };
   if(!onnxModel.SetInputShape(0, ishape) || !onnxModel.SetOutputShape(0, oshape))
      return INIT_FAILED;
   hAdx = iADX(_Symbol, PERIOD_CURRENT, 14);
   if(hAdx == INVALID_HANDLE) return INIT_FAILED;

   IndicatorSetInteger(INDICATOR_DIGITS, 4);
   IndicatorSetString(INDICATOR_SHORTNAME, "EA2027-I07 ONNX Signal Board");

   SetIndexBuffer(0, bufScore, INDICATOR_DATA);
   SetIndexBuffer(1, bufConf, INDICATOR_DATA);
   SetIndexBuffer(2, bufConfColor, INDICATOR_COLOR_INDEX);
   SetIndexBuffer(3, bufBuy, INDICATOR_DATA);
   SetIndexBuffer(4, bufSell, INDICATOR_DATA);

   PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_LINE);
   PlotIndexSetString(0, PLOT_LABEL, "ONNX Score");
   PlotIndexSetInteger(0, PLOT_LINE_WIDTH, 2);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, InpNeutralColor);
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(1, PLOT_DRAW_TYPE, DRAW_HISTOGRAM);
   PlotIndexSetString(1, PLOT_LABEL, "|Score|");
   PlotIndexSetInteger(1, PLOT_COLOR_INDEXES, 3);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, 0, InpNeutralColor);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, 1, InpBullColor);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, 2, InpBearColor);
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(2, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(2, PLOT_ARROW, 233);
   PlotIndexSetString(2, PLOT_LABEL, "ONNX Buy");
   PlotIndexSetInteger(2, PLOT_LINE_COLOR, InpBullColor);
   PlotIndexSetDouble(2, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(3, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(3, PLOT_ARROW, 234);
   PlotIndexSetString(3, PLOT_LABEL, "ONNX Sell");
   PlotIndexSetInteger(3, PLOT_LINE_COLOR, InpBearColor);
   PlotIndexSetDouble(3, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   onnxModel.Release();
   if(hAdx != INVALID_HANDLE) IndicatorRelease(hAdx);
   for(int r = 0; r <= 7; r++)
   {
      string name = "EA2027_I07_L" + IntegerToString(r);
      if(ObjectFind(0, name) >= 0) ObjectDelete(0, name);
   }
   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
{
   int b = rates_total - 2;
   if(b < FEAT_LOOKBACK + 30) return 0;
   if(!onnxModel.IsReady()) return 0;
   if(time[b] == gLastInferBar) return(rates_total);

   ArraySetAsSeries(time, false);
   BuildH4();
   int need = FEAT_LOOKBACK + InpHistoryBars + 25;
   double h[], l[], c[];
   if(CopyHigh(_Symbol, PERIOD_CURRENT, 1, need, h) != need) return 0;
   if(CopyLow(_Symbol,  PERIOD_CURRENT, 1, need, l) != need) return 0;
   if(CopyClose(_Symbol,PERIOD_CURRENT, 1, need, c) != need) return 0;
   long tv[];
   if(CopyTickVolume(_Symbol, PERIOD_CURRENT, 1, need, tv) != need) return 0;
   ArraySetAsSeries(h, false); ArraySetAsSeries(l, false); ArraySetAsSeries(c, false);
   ArraySetAsSeries(tv, false);

   double adxRaw[];
   if(CopyBuffer(hAdx, 0, 1, need, adxRaw) != need) return 0;
   ArraySetAsSeries(adxRaw, false);

   double e20[], e50[], tr[], atr[], atr50[], vma[], structState[];
   EmaSeries(c, e20, 20); EmaSeries(c, e50, 50);
   TrueRange(h, l, c, tr);
   double s14 = 0.0, s50 = 0.0;
   ArrayResize(atr, need); ArrayResize(atr50, need);
   for(int i = 0; i < need; i++)
   {
      s14 += tr[i]; s50 += tr[i];
      if(i >= 14) s14 -= tr[i-14];
      if(i >= 50) s50 -= tr[i-50];
      atr[i] = MathMax(s14 / ((i >= 14) ? 14.0 : (i + 1.0)), _Point * 0.1);
      atr50[i] = MathMax(s50 / ((i >= 50) ? 50.0 : (i + 1.0)), _Point * 0.1);
   }
   ArrayResize(vma, need);
   double vs = 0.0;
   for(int i = 0; i < need; i++)
   {
      double vv = (double)tv[i];
      vs += vv;
      if(i >= 20) vs -= vv;
      vma[i] = MathMax(vs / ((i >= 20) ? 20.0 : (i + 1.0)), 1.0);
   }
   BuildStructure(h, l, need, structState);

   for(int k = 0; k < rates_total; k++)
   {
      bufScore[k] = EMPTY_VALUE; bufConf[k] = EMPTY_VALUE;
      bufBuy[k] = EMPTY_VALUE; bufSell[k] = EMPTY_VALUE;
   }

   gLastSignal = 0;
   for(int j = 0; j < InpHistoryBars; j++)
   {
      int m = need - 1 - j;
      int bar = b - j;
      if(bar < 0) continue;
      // H4 direction aligned to this chart bar
      int h4idx = FindLastLe(gH4T, gH4N, time[bar]);
      double h4dir = (h4idx >= 0) ? gH4Dir[h4idx] : 0.0;
      // Build the 10 features directly (training feature order).
      float feats[]; float out[];
      ArrayResize(feats, ONNX_N_INPUTS); ArrayResize(out, ONNX_N_OUTPUTS);
      feats[0] = (float)TanhFast((c[m] - e20[m]) / (2.0 * atr[m]));
      feats[1] = (float)TanhFast((c[m] - e50[m]) / (3.0 * atr[m]));
      feats[2] = (float)TanhFast((e20[m] - e50[m]) / (2.0 * atr[m]));
      feats[3] = (float)TanhFast((c[m] - c[m-10]) / (3.0 * atr[m]));
      feats[4] = (float)TanhFast((c[m] - c[m-20]) / (5.0 * atr[m]));
      feats[5] = (float)TanhFast(atr[m] / atr50[m] - 1.0);
      feats[6] = (float)((structState[m] - 50.0) / 50.0);
      feats[7] = (float)TanhFast(1.0 / vma[m] - 1.0);
      feats[8] = (float)h4dir;
      feats[9] = (float)TanhFast((adxRaw[m] - 20.0) / 20.0);
      if(!onnxModel.Predict(feats, out)) continue;
      double score = out[0];

      if(InpShowScore)
      {
         bufScore[bar] = score;
         bufConf[bar] = MathAbs(score);
      }
      if(j == 0) gLastScore = score;

      if(InpShowArrows && MathAbs(score) >= InpThreshold)
      {
         if(score > 0 && (!InpUseH4Filter || h4dir > 0)) { bufBuy[bar] = score + 0.05; if(j == 0) gLastSignal = 1; }
         else if(score < 0 && (!InpUseH4Filter || h4dir < 0)) { bufSell[bar] = score - 0.05; if(j == 0) gLastSignal = -1; }
      }
   }

   for(int k = 0; k < rates_total; k++)
   {
      if(bufConf[k] == EMPTY_VALUE) continue;
      if(bufConf[k] >= InpThreshold) bufConfColor[k] = (bufScore[k] > 0) ? 1 : 2;
      else bufConfColor[k] = 0;
   }

   if(InpAlerts && gLastSignal != 0 && time[b] != gLastAlertTime)
   {
      Alert("EA2027-I07 ONNX ", _Symbol, " ", (gLastSignal > 0 ? "BUY" : "SELL"),
            " score=", DoubleToString(gLastScore, 4));
      gLastAlertTime = time[b];
   }
   gLastInferBar = time[b];
   UpdateDashboard(time[b]);
   return(rates_total);
}
//+------------------------------------------------------------------+
