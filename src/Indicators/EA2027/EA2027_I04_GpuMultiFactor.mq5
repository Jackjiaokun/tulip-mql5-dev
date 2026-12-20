//+------------------------------------------------------------------+
//| EA2027-I04 GpuMultiFactor                                         |
//| Serial: EA2027-I04 | Version: 1.00                                |
//| Four-factor confluence oscillator (trend / momentum / structure / |
//| mean reversion). Factor weights and entry threshold are selected  |
//| offline by scripts/gpu_optimize_i04.py on RTX 2080 Ti and compiled |
//| in from <EA2027/I04Weights.mqh>.                                  |
//| Signals use CLOSED bars only; no repaint.                         |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict
#property indicator_separate_window
#property indicator_buffers 5
#property indicator_plots   4

#include <EA2027/I04Weights.mqh>

input group "GPU-selected defaults (override allowed)"
input double InpWTrend     = I04_W_TREND;      // trend factor weight
input double InpWMomentum  = I04_W_MOMENTUM;   // momentum factor weight
input double InpWStructure = I04_W_STRUCTURE;  // market structure weight
input double InpWReversion = I04_W_REVERSION;  // mean reversion weight
input double InpThreshold  = I04_THRESHOLD;    // buy >= TH, sell <= 100-TH

input group "Display"
input bool   InpShowHist   = true;
input bool   InpShowArrows = true;
input bool   InpShowDashboard = true;
input bool   InpAlerts     = false;
input color  InpBullColor  = clrTomato;
input color  InpBearColor  = clrSeaGreen;
input color  InpNeutralColor = clrSilver;

//+------------------------------------------------------------------+
double bufScore[], bufHist[], bufHistColor[], bufBuy[], bufSell[];
double gEma20[], gEma50[], gAtr[], gSd20[];
double gTrend[], gMom[], gRev[], gScore[], gStructState[];
int    gShI[], gSlI[], gOrderType[];
double gShP[], gSlP[];
int    gShN = 0, gSlN = 0;
datetime gLastStructBar = 0;
double gLastScore = 50.0, gLastTrend = 50.0, gLastMom = 50.0;
double gLastStruct = 50.0, gLastRev = 50.0;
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
void RebuildStructure(const datetime &time[], const double &high[], const double &low[], int rates_total)
{
   if(time[rates_total-2] == gLastStructBar) return;
   gLastStructBar = time[rates_total-2];
   ArrayResize(gShI, 0); ArrayResize(gShP, 0); gShN = 0;
   ArrayResize(gSlI, 0); ArrayResize(gSlP, 0); gSlN = 0;
   ArrayResize(gOrderType, 0);
   ArrayResize(gStructState, rates_total);
   for(int i = 0; i < rates_total; i++) gStructState[i] = 50.0;

   int last = rates_total - 2 - 3;
   if(last < 4) return;
   for(int i = 3; i <= last; i++)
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
         if(gShP[ph-1] > gShP[ph-2] && gSlP[pl-1] > gSlP[pl-2]) gStructState[b] = 100.0;
         else if(gShP[ph-1] < gShP[ph-2] && gSlP[pl-1] < gSlP[pl-2]) gStructState[b] = 0.0;
      }
   }
}

//+------------------------------------------------------------------+
void SetLabel(int row, string text, color clr)
{
   string name = "EA2027_I04_L" + IntegerToString(row);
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

   SetLabel(0, "EA2027-I04  GPU MULTIFACTOR", InpNeutralColor);
   SetLabel(1, "WEIGHTS : T " + DoubleToString(InpWTrend, 3) + "  M " + DoubleToString(InpWMomentum, 3) +
              "  S " + DoubleToString(InpWStructure, 3) + "  R " + DoubleToString(InpWReversion, 3), InpNeutralColor);
   SetLabel(2, "THRESH  : " + DoubleToString(InpThreshold, 1) + " / " + DoubleToString(100.0 - InpThreshold, 1), InpNeutralColor);
   SetLabel(3, "GPU SCORE: sharpe " + DoubleToString(I04_SHARPE, 4) + "  pf " + DoubleToString(I04_PF, 3) +
              "  n " + IntegerToString(I04_TRADES), InpNeutralColor);
   SetLabel(4, "FACTORS : T " + DoubleToString(gLastTrend, 1) + "  M " + DoubleToString(gLastMom, 1) +
              "  S " + DoubleToString(gLastStruct, 1) + "  R " + DoubleToString(gLastRev, 1), InpNeutralColor);
   SetLabel(5, "SCORE   : " + DoubleToString(gLastScore, 2), (gLastScore >= InpThreshold ? InpBullColor :
            (gLastScore <= 100.0 - InpThreshold ? InpBearColor : InpNeutralColor)));
   SetLabel(6, "LAST SIG: " + sigText, sigColor);
   SetLabel(7, "ENGINE  : CUDA offline weights, closed bars only", InpNeutralColor);
   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnInit()
{
   if(InpWTrend < 0.0 || InpWMomentum < 0.0 || InpWStructure < 0.0 || InpWReversion < 0.0 ||
      InpWTrend + InpWMomentum + InpWStructure + InpWReversion <= 0.0 ||
      InpThreshold < 50.0 || InpThreshold > 100.0)
      return INIT_PARAMETERS_INCORRECT;

   IndicatorSetInteger(INDICATOR_DIGITS, 2);
   IndicatorSetString(INDICATOR_SHORTNAME, "EA2027-I04 GPU MultiFactor");

   SetIndexBuffer(0, bufScore, INDICATOR_DATA);
   SetIndexBuffer(1, bufHist, INDICATOR_DATA);
   SetIndexBuffer(2, bufHistColor, INDICATOR_COLOR_INDEX);
   SetIndexBuffer(3, bufBuy, INDICATOR_DATA);
   SetIndexBuffer(4, bufSell, INDICATOR_DATA);

   PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_LINE);
   PlotIndexSetString(0, PLOT_LABEL, "Confluence Score");
   PlotIndexSetInteger(0, PLOT_LINE_WIDTH, 2);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, InpNeutralColor);
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(1, PLOT_DRAW_TYPE, DRAW_HISTOGRAM);
   PlotIndexSetString(1, PLOT_LABEL, "Score - 50");
   PlotIndexSetInteger(1, PLOT_COLOR_INDEXES, 3);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, 0, InpNeutralColor);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, 1, InpBullColor);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, 2, InpBearColor);
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(2, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(2, PLOT_ARROW, 233);
   PlotIndexSetString(2, PLOT_LABEL, "GPU Buy");
   PlotIndexSetInteger(2, PLOT_LINE_COLOR, InpBullColor);
   PlotIndexSetDouble(2, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(3, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(3, PLOT_ARROW, 234);
   PlotIndexSetString(3, PLOT_LABEL, "GPU Sell");
   PlotIndexSetInteger(3, PLOT_LINE_COLOR, InpBearColor);
   PlotIndexSetDouble(3, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   IndicatorSetInteger(INDICATOR_LEVELS, 2);
   IndicatorSetDouble(INDICATOR_LEVELVALUE, 0, InpThreshold);
   IndicatorSetDouble(INDICATOR_LEVELVALUE, 1, 100.0 - InpThreshold);
   IndicatorSetInteger(INDICATOR_LEVELCOLOR, 0, InpBullColor);
   IndicatorSetInteger(INDICATOR_LEVELCOLOR, 1, InpBearColor);

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   for(int r = 0; r <= 7; r++)
   {
      string name = "EA2027_I04_L" + IntegerToString(r);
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
   if(rates_total < 210) return 0;
   ArraySetAsSeries(time, false); ArraySetAsSeries(high, false);
   ArraySetAsSeries(low, false);  ArraySetAsSeries(close, false);
   RebuildStructure(time, high, low, rates_total);

   ArrayResize(gEma20, rates_total); ArrayResize(gEma50, rates_total);
   ArrayResize(gAtr, rates_total);   ArrayResize(gSd20, rates_total);
   ArrayResize(gTrend, rates_total); ArrayResize(gMom, rates_total);
   ArrayResize(gRev, rates_total);   ArrayResize(gScore, rates_total);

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
      double prevClose = (i > 0) ? close[i-1] : close[0];
      trArr[i] = MathMax(high[i] - low[i], MathMax(MathAbs(high[i] - prevClose), MathAbs(low[i] - prevClose)));
   }
   double sumTr = 0.0;
   for(int i = 0; i < rates_total; i++)
   {
      sumTr += trArr[i];
      if(i >= 14) sumTr -= trArr[i-14];
      gAtr[i] = MathMax(sumTr / ((i >= 14) ? 14.0 : (i + 1.0)), _Point * 0.1);
   }

   double sum = 0.0, sumsq = 0.0;
   for(int i = 0; i < rates_total; i++)
   {
      sum += close[i]; sumsq += close[i] * close[i];
      if(i >= 20) { sum -= close[i-20]; sumsq -= close[i-20] * close[i-20]; }
      int w = i + 1; if(w > 20) w = 20;
      double mean = sum / w;
      double var = sumsq / w - mean * mean;
      if(var < 0.0) var = 0.0;
      gSd20[i] = MathMax(MathSqrt(var), _Point * 0.1);
   }

   for(int i = 0; i < rates_total; i++)
   {
      double blended = 0.5 * (close[i] - gEma50[i]) + 0.5 * (gEma20[i] - gEma50[i]);
      gTrend[i] = 50.0 + 50.0 * TanhFast(blended / (2.0 * gAtr[i]));
      double momPrev = (i >= 10) ? close[i-10] : close[0];
      gMom[i] = 50.0 + 50.0 * TanhFast((close[i] - momPrev) / (3.0 * gAtr[i]));
      gRev[i] = 50.0 - 50.0 * TanhFast(((close[i] - gEma20[i]) / gSd20[i]) / 2.0);
      gScore[i] = InpWTrend * gTrend[i] + InpWMomentum * gMom[i] +
                  InpWStructure * gStructState[i] + InpWReversion * gRev[i];
      if(gScore[i] < 0.0) gScore[i] = 0.0;
      if(gScore[i] > 100.0) gScore[i] = 100.0;
   }

   int start = (prev_calculated <= 0) ? 200 : prev_calculated - 1;
   if(start < 200) start = 200;
   if(start > rates_total - 1) start = rates_total - 1;

   for(int k = start; k < rates_total; k++)
   {
      bufScore[k] = gScore[k];
      if(InpShowHist)
      {
         bufHist[k] = gScore[k] - 50.0;
         if(gScore[k] >= InpThreshold) bufHistColor[k] = 1;
         else if(gScore[k] <= 100.0 - InpThreshold) bufHistColor[k] = 2;
         else bufHistColor[k] = 0;
      }
      else bufHist[k] = EMPTY_VALUE;
      bufBuy[k] = EMPTY_VALUE;
      bufSell[k] = EMPTY_VALUE;
   }

   int b = rates_total - 2;   // last closed bar
   gLastScore = (b >= 0) ? gScore[b] : 50.0;
   gLastTrend = (b >= 0) ? gTrend[b] : 50.0;
   gLastMom = (b >= 0) ? gMom[b] : 50.0;
   gLastStruct = (b >= 0) ? gStructState[b] : 50.0;
   gLastRev = (b >= 0) ? gRev[b] : 50.0;
   gLastSignal = 0;
   if(InpShowArrows && b >= 200)
   {
      bufBuy[b] = EMPTY_VALUE;
      bufSell[b] = EMPTY_VALUE;
      if(gScore[b] >= InpThreshold) { bufBuy[b] = gScore[b] + 3.0; gLastSignal = 1; }
      else if(gScore[b] <= 100.0 - InpThreshold) { bufSell[b] = gScore[b] - 3.0; gLastSignal = -1; }
      if(InpAlerts && gLastSignal != 0 && time[b] != gLastAlertTime)
      {
         Alert("EA2027-I04 ", _Symbol, " ", (gLastSignal > 0 ? "BUY" : "SELL"),
               " score=", DoubleToString(gScore[b], 2));
         gLastAlertTime = time[b];
      }
   }

   UpdateDashboard(time[rates_total-1]);
   return(rates_total);
}
//+------------------------------------------------------------------+
