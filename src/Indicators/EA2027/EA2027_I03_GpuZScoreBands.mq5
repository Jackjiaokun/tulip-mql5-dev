//+------------------------------------------------------------------+
//| EA2027-I03 GpuZScoreBands                                         |
//| Serial: EA2027-I03 | Version: 1.00                                |
//| Z-score deviation bands around an EMA basis.                      |
//| Default parameters are selected offline by scripts/               |
//| gpu_optimize_i03.py on RTX 2080 Ti over 5y XAUUSD H1 data and     |
//| compiled in from <EA2027/I03Params.mqh>.                          |
//| Signals use CLOSED bars only; no repaint.                         |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict
#property indicator_chart_window
#property indicator_buffers 6
#property indicator_plots   6

#include <EA2027/I03Params.mqh>

input group "GPU-selected defaults (override allowed)"
input int    InpBasisPeriod = I03_BASIS;      // EMA basis period from CUDA search
input int    InpNormPeriod  = I03_NORM;       // rolling std period from CUDA search
input double InpThreshold   = I03_THRESHOLD;  // z-score entry threshold
input int    InpMode        = I03_MODE;       // 0 = mean reversion, 1 = trend following

input group "Display"
input bool   InpShowBands   = true;
input bool   InpShowArrows  = true;
input bool   InpShowDashboard = true;
input bool   InpAlerts      = false;
input color  InpBullColor   = clrTomato;
input color  InpBearColor   = clrSeaGreen;
input color  InpNeutralColor = clrSilver;

//+------------------------------------------------------------------+
double bufBasis[], bufUpper[], bufLower[], bufBuy[], bufSell[], bufZ[];
double gEma[], gSd[], gZ[];
double gLastZ = 0.0;
int    gLastSignal = 0;
datetime gDashBar = 0;
datetime gLastAlertTime = 0;

//+------------------------------------------------------------------+
void SetLabel(int row, string text, color clr)
{
   string name = "EA2027_I03_L" + IntegerToString(row);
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

   string modeText = (InpMode == 0) ? "MEAN REVERSION" : "TREND FOLLOWING";
   string sigText = "NONE";
   color sigColor = InpNeutralColor;
   if(gLastSignal > 0) { sigText = "BUY"; sigColor = InpBullColor; }
   else if(gLastSignal < 0) { sigText = "SELL"; sigColor = InpBearColor; }

   SetLabel(0, "EA2027-I03  GPU Z-SCORE BANDS", InpNeutralColor);
   SetLabel(1, "MODE      : " + modeText, (InpMode == 0 ? InpBearColor : InpBullColor));
   SetLabel(2, "GPU PARAM : basis=" + IntegerToString(I03_BASIS) + " std=" + IntegerToString(I03_NORM) +
              " th=" + DoubleToString(I03_THRESHOLD, 1), InpNeutralColor);
   SetLabel(3, "GPU SCORE : sharpe=" + DoubleToString(I03_SHARPE, 4) + " pf=" + DoubleToString(I03_PF, 3) +
              " n=" + IntegerToString(I03_TRADES), InpNeutralColor);
   SetLabel(4, "ACTIVE    : basis=" + IntegerToString(InpBasisPeriod) + " std=" + IntegerToString(InpNormPeriod) +
              " th=" + DoubleToString(InpThreshold, 2), InpNeutralColor);
   SetLabel(5, "Z-SCORE   : " + DoubleToString(gLastZ, 2), (gLastZ > 0 ? InpBearColor : InpBullColor));
   SetLabel(6, "BANDS     : +" + DoubleToString(InpThreshold, 2) + "s / 0 / -" + DoubleToString(InpThreshold, 2) + "s", InpNeutralColor);
   SetLabel(7, "LAST SIG  : " + sigText, sigColor);
   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnInit()
{
   if(InpBasisPeriod < 2 || InpNormPeriod < 2 || InpThreshold <= 0.0)
      return INIT_PARAMETERS_INCORRECT;

   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);
   IndicatorSetString(INDICATOR_SHORTNAME, "EA2027-I03 GPU Z-Score Bands");

   SetIndexBuffer(0, bufBasis, INDICATOR_DATA);
   SetIndexBuffer(1, bufUpper, INDICATOR_DATA);
   SetIndexBuffer(2, bufLower, INDICATOR_DATA);
   SetIndexBuffer(3, bufBuy, INDICATOR_DATA);
   SetIndexBuffer(4, bufSell, INDICATOR_DATA);
   SetIndexBuffer(5, bufZ, INDICATOR_DATA);

   PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_LINE);
   PlotIndexSetString(0, PLOT_LABEL, "Basis EMA");
   PlotIndexSetInteger(0, PLOT_LINE_WIDTH, 1);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, InpNeutralColor);
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(1, PLOT_DRAW_TYPE, DRAW_LINE);
   PlotIndexSetString(1, PLOT_LABEL, "Upper Band");
   PlotIndexSetInteger(1, PLOT_LINE_STYLE, STYLE_DOT);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, InpBearColor);
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(2, PLOT_DRAW_TYPE, DRAW_LINE);
   PlotIndexSetString(2, PLOT_LABEL, "Lower Band");
   PlotIndexSetInteger(2, PLOT_LINE_STYLE, STYLE_DOT);
   PlotIndexSetInteger(2, PLOT_LINE_COLOR, InpBullColor);
   PlotIndexSetDouble(2, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(3, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(3, PLOT_ARROW, 233);
   PlotIndexSetString(3, PLOT_LABEL, "BUY");
   PlotIndexSetInteger(3, PLOT_LINE_COLOR, InpBullColor);
   PlotIndexSetDouble(3, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(4, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(4, PLOT_ARROW, 234);
   PlotIndexSetString(4, PLOT_LABEL, "SELL");
   PlotIndexSetInteger(4, PLOT_LINE_COLOR, InpBearColor);
   PlotIndexSetDouble(4, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(5, PLOT_DRAW_TYPE, DRAW_NONE);
   PlotIndexSetString(5, PLOT_LABEL, "Z-Score (iCustom)");

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   for(int r = 0; r <= 7; r++)
   {
      string name = "EA2027_I03_L" + IntegerToString(r);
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
   int need = InpBasisPeriod + InpNormPeriod + 10;
   if(rates_total < need) return 0;

   ArraySetAsSeries(time, false);
   ArraySetAsSeries(high, false);
   ArraySetAsSeries(low, false);
   ArraySetAsSeries(close, false);

   ArrayResize(gEma, rates_total);
   ArrayResize(gSd, rates_total);
   ArrayResize(gZ, rates_total);

   double a = 2.0 / (InpBasisPeriod + 1.0);
   gEma[0] = close[0];
   for(int i = 1; i < rates_total; i++)
      gEma[i] = a * close[i] + (1.0 - a) * gEma[i-1];

   double sum = 0.0, sumsq = 0.0;
   double minSd = _Point * 0.5;
   for(int i = 0; i < rates_total; i++)
   {
      sum += close[i];
      sumsq += close[i] * close[i];
      if(i >= InpNormPeriod)
      {
         sum -= close[i - InpNormPeriod];
         sumsq -= close[i - InpNormPeriod] * close[i - InpNormPeriod];
      }
      int w = i + 1;
      if(w > InpNormPeriod) w = InpNormPeriod;
      double mean = sum / w;
      double var = sumsq / w - mean * mean;
      if(var < 0.0) var = 0.0;
      double sd = MathSqrt(var);
      if(sd < minSd) sd = minSd;
      gSd[i] = sd;
      gZ[i] = (close[i] - gEma[i]) / sd;
   }

   int start = (prev_calculated <= 0) ? 0 : prev_calculated - 1;
   if(start < 0) start = 0;
   if(start > rates_total - 1) start = rates_total - 1;

   for(int k = start; k < rates_total; k++)
   {
      bufBasis[k] = gEma[k];
      if(InpShowBands)
      {
         bufUpper[k] = gEma[k] + InpThreshold * gSd[k];
         bufLower[k] = gEma[k] - InpThreshold * gSd[k];
      }
      else
      {
         bufUpper[k] = EMPTY_VALUE;
         bufLower[k] = EMPTY_VALUE;
      }
      bufZ[k] = gZ[k];
      bufBuy[k] = EMPTY_VALUE;
      bufSell[k] = EMPTY_VALUE;
   }

   int b = rates_total - 2;   // last closed bar
   gLastZ = (b >= 0) ? gZ[b] : 0.0;
   gLastSignal = 0;
   if(InpShowArrows && b >= 1)
   {
      double off = _Point * 20.0;
      bufBuy[b] = EMPTY_VALUE;
      bufSell[b] = EMPTY_VALUE;
      if(InpMode == 0)
      {
         if(gZ[b] > InpThreshold) { bufSell[b] = high[b] + off; gLastSignal = -1; }
         else if(gZ[b] < -InpThreshold) { bufBuy[b] = low[b] - off; gLastSignal = 1; }
      }
      else
      {
         if(gZ[b] > InpThreshold) { bufBuy[b] = low[b] - off; gLastSignal = 1; }
         else if(gZ[b] < -InpThreshold) { bufSell[b] = high[b] + off; gLastSignal = -1; }
      }
      if(InpAlerts && gLastSignal != 0 && time[b] != gLastAlertTime)
      {
         Alert("EA2027-I03 ", _Symbol, " ", (gLastSignal > 0 ? "BUY" : "SELL"), " z=", DoubleToString(gZ[b], 2));
         gLastAlertTime = time[b];
      }
   }

   UpdateDashboard(time[rates_total-1]);
   return(rates_total);
}
//+------------------------------------------------------------------+
