//+------------------------------------------------------------------+
//| EA2027-I06 GpuNeuralSignal                                        |
//| Serial: EA2027-I06 | Version: 1.00                                |
//| A tiny 10-8-1 MLP trained offline by scripts/train_i06.py on RTX  |
//| 2080 Ti predicts the next-20-bar return in ATR units. Weights are |
//| compiled in from <EA2027/I06Model.mqh>; the terminal runs the     |
//| forward pass locally, with no external file or CUDA dependency.   |
//| Features use CLOSED-bar-aligned H4/ADX/volume data; no repaint.    |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict
#property indicator_separate_window
#property indicator_buffers 5
#property indicator_plots   4

#include <EA2027/I06Model.mqh>

input group "Inference"
input double InpThreshold = I06_THRESHOLD;  // score above/below this triggers a signal
input bool   InpShowArrows = true;
input bool   InpShowDashboard = true;
input bool   InpAlerts = false;
input color  InpBullColor = clrTomato;
input color  InpBearColor = clrSeaGreen;
input color  InpNeutralColor = clrSilver;

//+------------------------------------------------------------------+
double bufScore[], bufHist[], bufHistColor[], bufBuy[], bufSell[];
double gEma20[], gEma50[], gAtr[], gAtr50[], gVolSma[], gAdx[], gStruct[], gScore[];
int    hAdx = INVALID_HANDLE;

datetime gH4T[]; double gH4E[], gH4Dir[]; int gH4N = 0;
int    gShI[], gSlI[], gOrderType[];
double gShP[], gSlP[];
int    gShN = 0, gSlN = 0;
datetime gLastH4Bar = 0, gLastStructBar = 0;
double gLastScore = 0.0, gLastF = 0.0, gLastF8 = 0.0, gLastF9 = 0.0;
int    gLastSignal = 0;
datetime gDashBar = 0, gLastAlertTime = 0;

//+------------------------------------------------------------------+
double TanhFast(double v)
{
   if(v > 10.0) return 1.0;
   if(v < -10.0) return -1.0;
   double e = MathExp(2.0 * v);
   return (e - 1.0) / (e + 1.0);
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
   if(probe[0] == gLastH4Bar && gH4N > 0) return;
   gLastH4Bar = probe[0];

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
void BuildStructure(const datetime &time[], const double &high[], const double &low[], int rates_total)
{
   if(time[rates_total-2] == gLastStructBar) return;
   gLastStructBar = time[rates_total-2];
   ArrayResize(gShI, 0); ArrayResize(gShP, 0); gShN = 0;
   ArrayResize(gSlI, 0); ArrayResize(gSlP, 0); gSlN = 0;
   ArrayResize(gOrderType, 0);
   ArrayResize(gStruct, rates_total);
   for(int i = 0; i < rates_total; i++) gStruct[i] = 50.0;

   int last = rates_total - 5;
   for(int i = 3; i < last; i++)
   {
      bool isHi = true, isLo = true;
      for(int j = i - 3; j <= i + 3; j++)
      {
         if(j == i) continue;
         if(high[j] >= high[i]) isHi = false;
         if(low[j]  <= low[i]) isLo = false;
         if(!isHi && !isLo) break;
      }
      if(high[i] - low[i] < 20.0 * _Point) continue;
      if(isHi) AddStructPoint(1, i, high[i]);
      else if(isLo) AddStructPoint(-1, i, low[i]);
   }

   int ph = 0, pl = 0;
   for(int b = 0; b < rates_total; b++)
   {
      while(ph < gShN && gShI[ph] + 3 <= b) ph++;
      while(pl < gSlN && gSlI[pl] + 3 <= b) pl++;
      if(ph >= 2 && pl >= 2)
      {
         if(gShP[ph-1] > gShP[ph-2] && gSlP[pl-1] > gSlP[pl-2]) gStruct[b] = 100.0;
         else if(gShP[ph-1] < gShP[ph-2] && gSlP[pl-1] < gSlP[pl-2]) gStruct[b] = 0.0;
      }
   }
}

//+------------------------------------------------------------------+
double NeuralForward(const double &f[])
{
   double hidden[];
   ArrayResize(hidden, 8);
   for(int h = 0; h < 8; h++)
   {
      double s = I06_B1[h];
      for(int j = 0; j < 10; j++) s += I06_W1[j][h] * f[j];
      hidden[h] = TanhFast(s);
   }
   double out = I06_B2;
   for(int h = 0; h < 8; h++) out += I06_W2[h] * hidden[h];
   return TanhFast(out);
}

//+------------------------------------------------------------------+
void SetLabel(int row, string text, color clr)
{
   string name = "EA2027_I06_L" + IntegerToString(row);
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

   SetLabel(0, "EA2027-I06  GPU NEURAL SIGNAL", InpNeutralColor);
   SetLabel(1, "MODEL   : 10-8-1 MLP (CUDA trained, local inference)", InpNeutralColor);
   SetLabel(2, "OOS     : corr " + DoubleToString(I06_TEST_CORR, 4) + "  acc " +
              DoubleToString(I06_TEST_ACC, 4) + "  pf " + DoubleToString(I06_TEST_PF, 3), InpNeutralColor);
   SetLabel(3, "THRESH  : " + DoubleToString(InpThreshold, 2) +
              "  (test sharpe " + DoubleToString(I06_TEST_SHARPE, 4) + ")", InpNeutralColor);
   SetLabel(4, "SCORE   : " + DoubleToString(gLastScore, 4), (gLastScore > 0 ? InpBullColor : InpBearColor));
   SetLabel(5, "F0/F8/F9: " + DoubleToString(gLastF, 3) + " / " + DoubleToString(gLastF8, 3) +
              " / " + DoubleToString(gLastF9, 3), InpNeutralColor);
   SetLabel(6, "SIGNAL  : " + sigText, sigColor);
   SetLabel(7, "NOTE    : weak edge, research only", InpNeutralColor);
   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnInit()
{
   if(InpThreshold <= 0.0 || InpThreshold >= 1.0)
      return INIT_PARAMETERS_INCORRECT;
   hAdx = iADX(_Symbol, PERIOD_CURRENT, 14);
   if(hAdx == INVALID_HANDLE)
   {
      Print("EA2027-I06: failed to create ADX handle");
      return INIT_FAILED;
   }

   IndicatorSetInteger(INDICATOR_DIGITS, 4);
   IndicatorSetString(INDICATOR_SHORTNAME, "EA2027-I06 GPU Neural Signal");

   SetIndexBuffer(0, bufScore, INDICATOR_DATA);
   SetIndexBuffer(1, bufHist, INDICATOR_DATA);
   SetIndexBuffer(2, bufHistColor, INDICATOR_COLOR_INDEX);
   SetIndexBuffer(3, bufBuy, INDICATOR_DATA);
   SetIndexBuffer(4, bufSell, INDICATOR_DATA);

   PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_LINE);
   PlotIndexSetString(0, PLOT_LABEL, "Neural Score");
   PlotIndexSetInteger(0, PLOT_LINE_WIDTH, 2);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, InpNeutralColor);
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(1, PLOT_DRAW_TYPE, DRAW_HISTOGRAM);
   PlotIndexSetString(1, PLOT_LABEL, "Score");
   PlotIndexSetInteger(1, PLOT_COLOR_INDEXES, 3);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, 0, InpNeutralColor);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, 1, InpBullColor);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, 2, InpBearColor);
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(2, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(2, PLOT_ARROW, 233);
   PlotIndexSetString(2, PLOT_LABEL, "Neural Buy");
   PlotIndexSetInteger(2, PLOT_LINE_COLOR, InpBullColor);
   PlotIndexSetDouble(2, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(3, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(3, PLOT_ARROW, 234);
   PlotIndexSetString(3, PLOT_LABEL, "Neural Sell");
   PlotIndexSetInteger(3, PLOT_LINE_COLOR, InpBearColor);
   PlotIndexSetDouble(3, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(hAdx != INVALID_HANDLE) IndicatorRelease(hAdx);
   for(int r = 0; r <= 7; r++)
   {
      string name = "EA2027_I06_L" + IntegerToString(r);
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
   if(rates_total < 260) return 0;
   double adxRaw[];
   if(CopyBuffer(hAdx, 0, 0, 0, adxRaw) != rates_total) return 0;
   ArraySetAsSeries(time, false); ArraySetAsSeries(high, false);
   ArraySetAsSeries(low, false);  ArraySetAsSeries(close, false);
   ArraySetAsSeries(tick_volume, false); ArraySetAsSeries(adxRaw, false);
   ArrayResize(gAdx, rates_total);
   for(int i = 0; i < rates_total; i++) gAdx[i] = adxRaw[i];

   BuildH4();
   BuildStructure(time, high, low, rates_total);

   ArrayResize(gEma20, rates_total); ArrayResize(gEma50, rates_total);
   ArrayResize(gAtr, rates_total);   ArrayResize(gAtr50, rates_total);
   ArrayResize(gVolSma, rates_total); ArrayResize(gScore, rates_total);

   double a20 = 2.0 / 21.0, a50 = 2.0 / 51.0;
   gEma20[0] = close[0]; gEma50[0] = close[0];
   for(int i = 1; i < rates_total; i++)
   {
      gEma20[i] = a20 * close[i] + (1.0 - a20) * gEma20[i-1];
      gEma50[i] = a50 * close[i] + (1.0 - a50) * gEma50[i-1];
   }

   double trArr[]; ArrayResize(trArr, rates_total);
   for(int i = 0; i < rates_total; i++)
   {
      double pc = (i > 0) ? close[i-1] : close[0];
      trArr[i] = MathMax(high[i] - low[i], MathMax(MathAbs(high[i] - pc), MathAbs(low[i] - pc)));
   }
   double s14 = 0.0, s50 = 0.0;
   for(int i = 0; i < rates_total; i++)
   {
      s14 += trArr[i]; s50 += trArr[i];
      if(i >= 14) s14 -= trArr[i-14];
      if(i >= 50) s50 -= trArr[i-50];
      gAtr[i] = MathMax(s14 / ((i >= 14) ? 14.0 : (i + 1.0)), _Point * 0.1);
      gAtr50[i] = MathMax(s50 / ((i >= 50) ? 50.0 : (i + 1.0)), _Point * 0.1);
   }

   double vs = 0.0;
   for(int i = 0; i < rates_total; i++)
   {
      double vv = (double)tick_volume[i];
      if(vv <= 0.0) vv = 1.0;
      vs += vv;
      if(i >= 20) vs -= (double)tick_volume[i-20];
      gVolSma[i] = MathMax(vs / ((i >= 20) ? 20.0 : (i + 1.0)), 1.0);
   }

   for(int i = 0; i < rates_total; i++)
   {
      double f[];
      ArrayResize(f, 10);
      f[0] = TanhFast((close[i] - gEma20[i]) / (2.0 * gAtr[i]));
      f[1] = TanhFast((close[i] - gEma50[i]) / (3.0 * gAtr[i]));
      f[2] = TanhFast((gEma20[i] - gEma50[i]) / (2.0 * gAtr[i]));
      double c10 = (i >= 10) ? close[i-10] : close[0];
      double c20 = (i >= 20) ? close[i-20] : close[0];
      f[3] = TanhFast((close[i] - c10) / (3.0 * gAtr[i]));
      f[4] = TanhFast((close[i] - c20) / (5.0 * gAtr[i]));
      f[5] = TanhFast(gAtr[i] / gAtr50[i] - 1.0);
      f[6] = (gStruct[i] - 50.0) / 50.0;
      double vv = (double)tick_volume[i];
      if(vv <= 0.0) vv = 1.0;
      f[7] = TanhFast(vv / gVolSma[i] - 1.0);
      int h4idx = FindLastLe(gH4T, gH4N, time[i]);
      f[8] = (h4idx >= 0) ? gH4Dir[h4idx] : 0.0;
      f[9] = TanhFast((gAdx[i] - 20.0) / 20.0);
      if(i == rates_total - 2) { gLastF = f[0]; gLastF8 = f[8]; gLastF9 = f[9]; }
      gScore[i] = NeuralForward(f);
   }

   int start = (prev_calculated <= 0) ? 200 : prev_calculated - 1;
   if(start < 200) start = 200;
   if(start > rates_total - 1) start = rates_total - 1;
   for(int k = start; k < rates_total; k++)
   {
      bufScore[k] = gScore[k];
      bufHist[k] = gScore[k];
      if(gScore[k] > InpThreshold) bufHistColor[k] = 1;
      else if(gScore[k] < -InpThreshold) bufHistColor[k] = 2;
      else bufHistColor[k] = 0;
      bufBuy[k] = EMPTY_VALUE;
      bufSell[k] = EMPTY_VALUE;
   }

   int b = rates_total - 2;
   gLastScore = (b >= 0) ? gScore[b] : 0.0;
   gLastSignal = 0;
   if(InpShowArrows && b >= 200)
   {
      bufBuy[b] = EMPTY_VALUE;
      bufSell[b] = EMPTY_VALUE;
      if(gScore[b] > InpThreshold) { bufBuy[b] = gScore[b] + 0.1; gLastSignal = 1; }
      else if(gScore[b] < -InpThreshold) { bufSell[b] = gScore[b] - 0.1; gLastSignal = -1; }
      if(InpAlerts && gLastSignal != 0 && time[b] != gLastAlertTime)
      {
         Alert("EA2027-I06 ", _Symbol, " ", (gLastSignal > 0 ? "BUY" : "SELL"),
               " score=", DoubleToString(gScore[b], 4));
         gLastAlertTime = time[b];
      }
   }

   UpdateDashboard(time[rates_total-1]);
   return(rates_total);
}
//+------------------------------------------------------------------+
