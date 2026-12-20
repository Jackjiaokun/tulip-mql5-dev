//+------------------------------------------------------------------+
//| EA2027-Ixx TemplateIndicator                                      |
//| Serial: EA2027-Ixx | Version: 1.00                                |
//| Skeleton for EA2027 custom indicators.                            |
//| Conventions: closed-bar signals, no repaint, 0 errors/0 warnings. |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict
#property indicator_chart_window
#property indicator_buffers 3
#property indicator_plots   2

input group "Signal"
input int    InpEmaPeriod = 50;          // EMA period used as the reference line
input bool   InpShowArrows = true;       // draw cross arrows on closed bars

input group "Display"
input color  InpBullColor = clrTomato;   // close above EMA
input color  InpBearColor = clrSeaGreen; // close below EMA
input color  InpNeutralColor = clrSilver;
input bool   InpAlerts = false;

double bufLine[], bufLineColor[], bufSignal[];
int hEma = INVALID_HANDLE;

//+------------------------------------------------------------------+
int OnInit()
{
   if(InpEmaPeriod < 2) return INIT_PARAMETERS_INCORRECT;

   hEma = iMA(_Symbol, PERIOD_CURRENT, InpEmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(hEma == INVALID_HANDLE)
   {
      Print("TemplateIndicator: failed to create EMA handle");
      return INIT_FAILED;
   }

   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);
   IndicatorSetString(INDICATOR_SHORTNAME, "TemplateIndicator");

   SetIndexBuffer(0, bufLine, INDICATOR_DATA);
   SetIndexBuffer(1, bufLineColor, INDICATOR_COLOR_INDEX);
   SetIndexBuffer(2, bufSignal, INDICATOR_DATA);

   PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_LINE);
   PlotIndexSetString(0, PLOT_LABEL, "EMA");
   PlotIndexSetInteger(0, PLOT_LINE_WIDTH, 1);
   PlotIndexSetInteger(0, PLOT_COLOR_INDEXES, 3);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 0, InpNeutralColor);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 1, InpBullColor);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 2, InpBearColor);
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(1, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(1, PLOT_ARROW, 233);
   PlotIndexSetString(1, PLOT_LABEL, "Signal");
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(hEma != INVALID_HANDLE) IndicatorRelease(hEma);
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
   if(rates_total <= 0) return 0;
   if(BarsCalculated(hEma) < rates_total) return 0;

   double ema[];
   if(CopyBuffer(hEma, 0, 0, 0, ema) != rates_total) return 0;
   ArraySetAsSeries(ema, false);
   ArraySetAsSeries(close, false);
   ArraySetAsSeries(high, false);
   ArraySetAsSeries(low, false);

   int start = (prev_calculated <= 0) ? 0 : prev_calculated - 1;
   if(start < 0) start = 0;
   if(start > rates_total - 1) start = rates_total - 1;

   for(int k = start; k < rates_total; k++)
   {
      bufLine[k] = ema[k];
      if(close[k] > ema[k]) bufLineColor[k] = 1;
      else if(close[k] < ema[k]) bufLineColor[k] = 2;
      else bufLineColor[k] = 0;

      bufSignal[k] = EMPTY_VALUE;
      if(InpShowArrows && k >= 2)
      {
         int b = k - 1;   // signal is read from the closed bar
         bool crossUp = (close[b] > ema[b] && close[b-1] <= ema[b-1]);
         bool crossDn = (close[b] < ema[b] && close[b-1] >= ema[b-1]);
         if(crossUp) bufSignal[k] = low[k] - _Point * 20.0;
         else if(crossDn) bufSignal[k] = high[k] + _Point * 20.0;
         if(InpAlerts && k == rates_total - 1 && (crossUp || crossDn))
            Alert("TemplateIndicator ", _Symbol, " ", (crossUp ? "BUY" : "SELL"));
      }
   }
   return(rates_total);
}
//+------------------------------------------------------------------+
