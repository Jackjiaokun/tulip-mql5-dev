//+------------------------------------------------------------------+
//| EA2027-I05 VolumeProfile                                          |
//| Serial: EA2027-I05 | Version: 1.00                                |
//| Rolling volume profile built from tick volume: POC, VAH, VAL and  |
//| the 70% value area. Price acceptance (breakout) and rejection     |
//| (failed auction) signals, both taken from CLOSED bars only.       |
//| Note: XAUUSD has no real exchange volume; tick volume is used as  |
//| a liquidity proxy.                                                |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict
#property indicator_chart_window
#property indicator_buffers 5
#property indicator_plots   5

enum ENUM_I05_MODE
{
   I05_ACCEPTANCE = 0,   // close breaks VAH/VAL: trend continuation
   I05_REJECTION,        // wick beyond VAH/VAL but close back: fade
   I05_BOTH              // either acceptance or rejection
};

input group "Volume profile"
input int    InpLookback = 24;          // closed bars in the profile window
input int    InpBins     = 48;          // price bins across the window range
input double InpValueArea= 0.70;        // value area fraction, e.g. 0.70

input group "Signals"
input ENUM_I05_MODE InpMode = I05_ACCEPTANCE;
input bool   InpUsePocSignal = false;   // also signal a POC cross

input group "Display"
input bool   InpShowLevels = true;
input bool   InpShowArrows = true;
input bool   InpShowDashboard = true;
input bool   InpAlerts     = false;
input color  InpBullColor  = clrTomato;
input color  InpBearColor  = clrSeaGreen;
input color  InpNeutralColor = clrSilver;
input color  InpPocColor   = clrGold;

//+------------------------------------------------------------------+
double bufBuy[], bufSell[], bufPOC[], bufVAH[], bufVAL[];
double gBinVol[];
double gPOC = 0.0, gVAH = 0.0, gVAL = 0.0;
double gTotalVol = 0.0, gPocVol = 0.0;
int    gPocBin = 0, gVaLo = 0, gVaHi = 0;
datetime gLastProfileBar = 0;
double gLastClose = 0.0, gLastHigh = 0.0, gLastLow = 0.0;
int    gLastSignal = 0;
datetime gDashBar = 0, gLastAlertTime = 0;

//+------------------------------------------------------------------+
void BuildProfile(const datetime &time[], const double &high[], const double &low[],
                  const long &tick_volume[], int rates_total)
{
   if(rates_total < InpLookback + 2) return;
   if(time[rates_total-2] == gLastProfileBar) return;
   gLastProfileBar = time[rates_total-2];

   int start = rates_total - 2 - InpLookback + 1;
   if(start < 0) start = 0;
   double minP = low[start], maxP = high[start];
   for(int i = start + 1; i <= rates_total - 2; i++)
   {
      if(low[i] < minP) minP = low[i];
      if(high[i] > maxP) maxP = high[i];
   }
   double step = (maxP - minP) / InpBins;
   if(step <= 0.0) step = _Point;

   ArrayResize(gBinVol, InpBins);
   for(int b = 0; b < InpBins; b++) gBinVol[b] = 0.0;

   for(int i = start; i <= rates_total - 2; i++)
   {
      int b1 = (int)MathFloor((low[i] - minP) / step);
      int b2 = (int)MathFloor((high[i] - minP) / step);
      if(b1 < 0) b1 = 0;
      if(b2 < 0) b2 = 0;
      if(b1 > InpBins-1) b1 = InpBins-1;
      if(b2 > InpBins-1) b2 = InpBins-1;
      double v = (double)tick_volume[i];
      if(v <= 0.0) v = 1.0;   // brokers without tick volume: equal weight per bar
      int span = b2 - b1 + 1;
      for(int b = b1; b <= b2; b++) gBinVol[b] += v / span;
   }

   gTotalVol = 0.0;
   gPocBin = 0;
   gPocVol = -1.0;
   for(int b = 0; b < InpBins; b++)
   {
      gTotalVol += gBinVol[b];
      if(gBinVol[b] > gPocVol) { gPocVol = gBinVol[b]; gPocBin = b; }
   }
   if(gTotalVol <= 0.0) gTotalVol = 1.0;

   int lo = gPocBin, hi = gPocBin;
   double acc = gPocVol;
   double target = InpValueArea * gTotalVol;
   while(acc < target && (lo > 0 || hi < InpBins-1))
   {
      double leftVol = (lo > 0) ? gBinVol[lo-1] : -1.0;
      double rightVol = (hi < InpBins-1) ? gBinVol[hi+1] : -1.0;
      if(leftVol > rightVol && lo > 0)
      {
         lo--;
         acc += gBinVol[lo];
      }
      else if(hi < InpBins-1)
      {
         hi++;
         acc += gBinVol[hi];
      }
      else break;
   }
   gVaLo = lo;
   gVaHi = hi;
   gPOC = minP + (gPocBin + 0.5) * step;
   gVAL = minP + lo * step;
   gVAH = minP + (hi + 1) * step;
}

//+------------------------------------------------------------------+
void SetLabel(int row, string text, color clr)
{
   string name = "EA2027_I05_L" + IntegerToString(row);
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

   string position = "IN VALUE AREA";
   color posColor = InpNeutralColor;
   if(gLastClose > gVAH) { position = "ABOVE VAH (acceptance)"; posColor = InpBullColor; }
   else if(gLastClose < gVAL) { position = "BELOW VAL (acceptance)"; posColor = InpBearColor; }
   string sigText = "NONE";
   color sigColor = InpNeutralColor;
   if(gLastSignal > 0) { sigText = "BUY"; sigColor = InpBullColor; }
   else if(gLastSignal < 0) { sigText = "SELL"; sigColor = InpBearColor; }

   SetLabel(0, "EA2027-I05  VOLUME PROFILE", InpNeutralColor);
   SetLabel(1, "WINDOW : " + IntegerToString(InpLookback) + " closed bars / " +
              IntegerToString(InpBins) + " bins", InpNeutralColor);
   SetLabel(2, "POC    : " + DoubleToString(gPOC, _Digits), InpPocColor);
   SetLabel(3, "VAH    : " + DoubleToString(gVAH, _Digits), InpBearColor);
   SetLabel(4, "VAL    : " + DoubleToString(gVAL, _Digits), InpBullColor);
   SetLabel(5, "VALUE  : " + DoubleToString(InpValueArea * 100.0, 0) + "%  range " +
              DoubleToString(gVAH - gVAL, _Digits), InpNeutralColor);
   SetLabel(6, "VOLUME : " + DoubleToString(gTotalVol, 0) + " ticks  POC " +
              DoubleToString(gPocVol, 0), InpNeutralColor);
   SetLabel(7, "PRICE  : " + position, posColor);
   SetLabel(8, "SIG    : " + sigText, sigColor);
   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnInit()
{
   if(InpLookback < 5 || InpBins < 8 || InpValueArea < 0.5 || InpValueArea > 0.95)
      return INIT_PARAMETERS_INCORRECT;

   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);
   IndicatorSetString(INDICATOR_SHORTNAME, "EA2027-I05 Volume Profile");

   SetIndexBuffer(0, bufBuy, INDICATOR_DATA);
   SetIndexBuffer(1, bufSell, INDICATOR_DATA);
   SetIndexBuffer(2, bufPOC, INDICATOR_DATA);
   SetIndexBuffer(3, bufVAH, INDICATOR_DATA);
   SetIndexBuffer(4, bufVAL, INDICATOR_DATA);

   PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(0, PLOT_ARROW, 233);
   PlotIndexSetString(0, PLOT_LABEL, "Buy");
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, InpBullColor);
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(1, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(1, PLOT_ARROW, 234);
   PlotIndexSetString(1, PLOT_LABEL, "Sell");
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, InpBearColor);
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(2, PLOT_DRAW_TYPE, DRAW_LINE);
   PlotIndexSetString(2, PLOT_LABEL, "POC");
   PlotIndexSetInteger(2, PLOT_LINE_WIDTH, 2);
   PlotIndexSetInteger(2, PLOT_LINE_COLOR, InpPocColor);
   PlotIndexSetDouble(2, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(3, PLOT_DRAW_TYPE, DRAW_LINE);
   PlotIndexSetString(3, PLOT_LABEL, "VAH");
   PlotIndexSetInteger(3, PLOT_LINE_STYLE, STYLE_DOT);
   PlotIndexSetInteger(3, PLOT_LINE_COLOR, InpBearColor);
   PlotIndexSetDouble(3, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(4, PLOT_DRAW_TYPE, DRAW_LINE);
   PlotIndexSetString(4, PLOT_LABEL, "VAL");
   PlotIndexSetInteger(4, PLOT_LINE_STYLE, STYLE_DOT);
   PlotIndexSetInteger(4, PLOT_LINE_COLOR, InpBullColor);
   PlotIndexSetDouble(4, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   for(int r = 0; r <= 8; r++)
   {
      string name = "EA2027_I05_L" + IntegerToString(r);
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
   if(rates_total < InpLookback + 10) return 0;

   ArraySetAsSeries(time, false);
   ArraySetAsSeries(high, false);
   ArraySetAsSeries(low, false);
   ArraySetAsSeries(close, false);
   ArraySetAsSeries(tick_volume, false);

   BuildProfile(time, high, low, tick_volume, rates_total);

   int start = (prev_calculated <= 0) ? 0 : prev_calculated - 1;
   if(start < 0) start = 0;
   if(start > rates_total - 1) start = rates_total - 1;

   for(int k = start; k < rates_total; k++)
   {
      bufBuy[k] = EMPTY_VALUE;
      bufSell[k] = EMPTY_VALUE;
      if(InpShowLevels)
      {
         bufPOC[k] = gPOC;
         bufVAH[k] = gVAH;
         bufVAL[k] = gVAL;
      }
      else
      {
         bufPOC[k] = EMPTY_VALUE;
         bufVAH[k] = EMPTY_VALUE;
         bufVAL[k] = EMPTY_VALUE;
      }
   }

   int b = rates_total - 2;   // last closed bar
   gLastClose = (b >= 0) ? close[b] : 0.0;
   gLastHigh = (b >= 0) ? high[b] : 0.0;
   gLastLow = (b >= 0) ? low[b] : 0.0;
   gLastSignal = 0;

   if(InpShowArrows && b >= 1)
   {
      bool acceptBuy  = (close[b] > gVAH && close[b-1] <= gVAH);
      bool acceptSell = (close[b] < gVAL && close[b-1] >= gVAL);
      bool rejectSell = (high[b] > gVAH && close[b] < gVAH);
      bool rejectBuy  = (low[b] < gVAL && close[b] > gVAL);
      bool buy = false, sell = false;
      if(InpMode == I05_ACCEPTANCE) { buy = acceptBuy; sell = acceptSell; }
      else if(InpMode == I05_REJECTION) { buy = rejectBuy; sell = rejectSell; }
      else { buy = acceptBuy || rejectBuy; sell = acceptSell || rejectSell; }

      if(InpUsePocSignal)
      {
         if(close[b] > gPOC && close[b-1] <= gPOC) buy = true;
         if(close[b] < gPOC && close[b-1] >= gPOC) sell = true;
      }
      if(buy && sell) { buy = false; sell = false; }   // ambiguous bar: skip

      double off = _Point * 20.0;
      bufBuy[b] = EMPTY_VALUE;
      bufSell[b] = EMPTY_VALUE;
      if(buy) { bufBuy[b] = low[b] - off; gLastSignal = 1; }
      else if(sell) { bufSell[b] = high[b] + off; gLastSignal = -1; }

      if(InpAlerts && gLastSignal != 0 && time[b] != gLastAlertTime)
      {
         Alert("EA2027-I05 ", _Symbol, " ", (gLastSignal > 0 ? "BUY" : "SELL"),
               " POC=", DoubleToString(gPOC, _Digits));
         gLastAlertTime = time[b];
      }
   }

   UpdateDashboard(time[rates_total-1]);
   return(rates_total);
}
//+------------------------------------------------------------------+
