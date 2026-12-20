//+------------------------------------------------------------------+
//| EA2027-I02 MarketStructure                                        |
//| Serial: EA2027-I02 | Version: 1.00                                |
//| Pure price-action market structure indicator.                     |
//| Detects confirmed swing highs/lows, classifies HH/HL vs LH/LL,    |
//| marks structure breakouts (BOS) and draws the live swing levels.  |
//| Swings are confirmed only after InpSwingRight closed bars: no     |
//| repaint, no future leakage.                                       |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict
#property indicator_chart_window
#property indicator_buffers 4
#property indicator_plots   4

input group "Swing detection"
input int    InpSwingLeft  = 3;       // bars before the swing point
input int    InpSwingRight = 3;       // bars after; confirmation delay
input double InpMinSwingPts= 20.0;    // minimum swing size in points, 0 = off

input group "Structure"
input bool   InpUseBos     = true;    // detect break of structure reversals
input int    InpAtrPeriod  = 14;      // used for distances and display

input group "Display"
input bool   InpShowSwings = true;
input bool   InpShowLevels = true;
input bool   InpShowSignals= true;
input bool   InpShowDashboard = true;
input bool   InpAlerts     = false;
input color  InpBullColor  = clrTomato;
input color  InpBearColor  = clrSeaGreen;
input color  InpNeutralColor = clrSilver;

//+------------------------------------------------------------------+
double bufSH[], bufSL[], bufBuy[], bufSell[];
int hAtr = INVALID_HANDLE;

datetime gLastBuilt = 0;
int      gShI[], gSlI[];
datetime gShT[], gSlT[];
double   gShP[], gSlP[];
int      gShN = 0, gSlN = 0;
int      gOrderType[], gOrderIdx[];
int      gStruct = 0;      // 1 = HH+HL, -1 = LH+LL, 0 = ranging
double   gLastAtr = 0.0;
double   gLastClose = 0.0;
datetime gDashBar = 0;
datetime gLastAlertTime = 0;

//+------------------------------------------------------------------+
int FindExact(const int &arr[], int n, int value)
{
   int lo = 0, hi = n - 1;
   while(lo <= hi)
   {
      int mid = (lo + hi) / 2;
      if(arr[mid] == value) return mid;
      if(arr[mid] < value) lo = mid + 1;
      else hi = mid - 1;
   }
   return -1;
}

//+------------------------------------------------------------------+
void AddPoint(int type, int idx, datetime t, double price)
{
   int ordN = ArraySize(gOrderType);
   if(ordN > 0 && gOrderType[ordN-1] == type)
   {
      if(type == 1)
      {
         if(price <= gShP[gShN-1]) return;
         gShP[gShN-1] = price; gShT[gShN-1] = t; gShI[gShN-1] = idx;
      }
      else
      {
         if(price >= gSlP[gSlN-1]) return;
         gSlP[gSlN-1] = price; gSlT[gSlN-1] = t; gSlI[gSlN-1] = idx;
      }
      return;
   }
   if(type == 1)
   {
      ArrayResize(gShI, gShN+1); ArrayResize(gShT, gShN+1); ArrayResize(gShP, gShN+1);
      gShI[gShN] = idx; gShT[gShN] = t; gShP[gShN] = price; gShN++;
   }
   else
   {
      ArrayResize(gSlI, gSlN+1); ArrayResize(gSlT, gSlN+1); ArrayResize(gSlP, gSlN+1);
      gSlI[gSlN] = idx; gSlT[gSlN] = t; gSlP[gSlN] = price; gSlN++;
   }
   ArrayResize(gOrderType, ordN+1); ArrayResize(gOrderIdx, ordN+1);
   gOrderType[ordN] = type;
   gOrderIdx[ordN] = (type == 1) ? gShN-1 : gSlN-1;
}

//+------------------------------------------------------------------+
void RebuildSwings(const datetime &time[], const double &high[], const double &low[], int rates_total)
{
   int last = rates_total - 2 - InpSwingRight;
   if(time[rates_total-2] == gLastBuilt) return;
   gLastBuilt = time[rates_total-2];

   ArrayResize(gShI, 0); ArrayResize(gShT, 0); ArrayResize(gShP, 0); gShN = 0;
   ArrayResize(gSlI, 0); ArrayResize(gSlT, 0); ArrayResize(gSlP, 0); gSlN = 0;
   ArrayResize(gOrderType, 0); ArrayResize(gOrderIdx, 0);
   gStruct = 0;

   if(last < InpSwingLeft + 1) return;
   for(int i = InpSwingLeft; i <= last; i++)
   {
      bool isHigh = true, isLow = true;
      for(int j = i - InpSwingLeft; j <= i + InpSwingRight; j++)
      {
         if(j == i) continue;
         if(high[j] >= high[i]) isHigh = false;
         if(low[j]  <= low[i])  isLow = false;
         if(!isHigh && !isLow) break;
      }
      double size = high[i] - low[i];
      if(InpMinSwingPts > 0.0 && size < InpMinSwingPts * _Point) continue;
      if(isHigh) AddPoint(1, i, time[i], high[i]);
      else if(isLow) AddPoint(-1, i, time[i], low[i]);
   }

   if(gShN >= 2 && gSlN >= 2)
   {
      bool hh = (gShP[gShN-1] > gShP[gShN-2]);
      bool hl = (gSlP[gSlN-1] > gSlP[gSlN-2]);
      bool lh = (gShP[gShN-1] < gShP[gShN-2]);
      bool ll = (gSlP[gSlN-1] < gSlP[gSlN-2]);
      if(hh && hl) gStruct = 1;
      else if(lh && ll) gStruct = -1;
   }
}

//+------------------------------------------------------------------+
void SetLabel(int row, string text, color clr)
{
   string name = "EA2027_I02_L" + IntegerToString(row);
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
void UpdateLevelLine(string name, double price, color clr)
{
   if(ObjectFind(0, name) < 0) ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);
   ObjectSetDouble(0, name, OBJPROP_PRICE, price);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_DOT);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
}

//+------------------------------------------------------------------+
void UpdateDashboard()
{
   if(!InpShowDashboard || gDashBar == gLastBuilt) return;
   gDashBar = gLastBuilt;

   string structText = "RANGING / TRANSITION";
   color structColor = InpNeutralColor;
   if(gStruct == 1) { structText = "UPTREND (HH + HL)"; structColor = InpBullColor; }
   else if(gStruct == -1) { structText = "DOWNTREND (LH + LL)"; structColor = InpBearColor; }

   double sh = (gShN > 0) ? gShP[gShN-1] : 0.0;
   double sl = (gSlN > 0) ? gSlP[gSlN-1] : 0.0;
   datetime shT = (gShN > 0) ? gShT[gShN-1] : 0;
   datetime slT = (gSlN > 0) ? gSlT[gSlN-1] : 0;
   double atr = gLastAtr;
   double distH = (sh > 0.0 && atr > 0.0) ? (sh - gLastClose) / atr : 0.0;
   double distL = (sl > 0.0 && atr > 0.0) ? (gLastClose - sl) / atr : 0.0;

   SetLabel(0, "EA2027-I02  MARKET STRUCTURE", InpNeutralColor);
   SetLabel(1, "SWING L/R : " + IntegerToString(InpSwingLeft) + " / " + IntegerToString(InpSwingRight), InpNeutralColor);
   SetLabel(2, "STRUCTURE : " + structText, structColor);
   if(gShN > 0)
      SetLabel(3, "LAST SH   : " + DoubleToString(sh, _Digits) + "  " + TimeToString(shT, TIME_MINUTES), InpBearColor);
   else SetLabel(3, "LAST SH   : --", InpNeutralColor);
   if(gSlN > 0)
      SetLabel(4, "LAST SL   : " + DoubleToString(sl, _Digits) + "  " + TimeToString(slT, TIME_MINUTES), InpBullColor);
   else SetLabel(4, "LAST SL   : --", InpNeutralColor);
   SetLabel(5, "ATR(" + IntegerToString(InpAtrPeriod) + ")     : " + DoubleToString(atr / _Point, 1) + " pts", InpNeutralColor);
   SetLabel(6, "DIST SH   : " + DoubleToString(distH, 2) + " ATR | SL " + DoubleToString(distL, 2) + " ATR", InpNeutralColor);
   SetLabel(7, "BOS       : " + (InpUseBos ? "break of last opposite swing" : "disabled"), InpNeutralColor);
   SetLabel(8, "RULE      : break SH in up / break SL in down", InpNeutralColor);
   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnInit()
{
   if(InpSwingLeft < 1 || InpSwingRight < 1 || InpMinSwingPts < 0.0 || InpAtrPeriod < 1)
      return INIT_PARAMETERS_INCORRECT;

   hAtr = iATR(_Symbol, PERIOD_CURRENT, InpAtrPeriod);
   if(hAtr == INVALID_HANDLE)
   {
      Print("EA2027-I02: failed to create ATR handle");
      return INIT_FAILED;
   }

   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);
   IndicatorSetString(INDICATOR_SHORTNAME, "EA2027-I02 Market Structure");

   SetIndexBuffer(0, bufSH, INDICATOR_DATA);
   SetIndexBuffer(1, bufSL, INDICATOR_DATA);
   SetIndexBuffer(2, bufBuy, INDICATOR_DATA);
   SetIndexBuffer(3, bufSell, INDICATOR_DATA);

   PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(0, PLOT_ARROW, 234);
   PlotIndexSetString(0, PLOT_LABEL, "Swing High");
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(1, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(1, PLOT_ARROW, 233);
   PlotIndexSetString(1, PLOT_LABEL, "Swing Low");
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(2, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(2, PLOT_ARROW, 233);
   PlotIndexSetString(2, PLOT_LABEL, "Structure Buy");
   PlotIndexSetInteger(2, PLOT_LINE_COLOR, InpBullColor);
   PlotIndexSetDouble(2, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(3, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(3, PLOT_ARROW, 234);
   PlotIndexSetString(3, PLOT_LABEL, "Structure Sell");
   PlotIndexSetInteger(3, PLOT_LINE_COLOR, InpBearColor);
   PlotIndexSetDouble(3, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   string lines[2] = {"EA2027_I02_SH", "EA2027_I02_SL"};
   for(int i = 0; i < 2; i++)
      if(ObjectFind(0, lines[i]) >= 0) ObjectDelete(0, lines[i]);
   for(int r = 0; r <= 8; r++)
   {
      string name = "EA2027_I02_L" + IntegerToString(r);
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
   int need = InpSwingLeft + InpSwingRight + 10;
   if(rates_total < need) return 0;

   double atr[];
   if(CopyBuffer(hAtr, 0, 0, 0, atr) != rates_total) return 0;
   ArraySetAsSeries(atr, false);
   ArraySetAsSeries(time, false); ArraySetAsSeries(high, false);
   ArraySetAsSeries(low, false);  ArraySetAsSeries(close, false);

   RebuildSwings(time, high, low, rates_total);
   gLastAtr = atr[rates_total-2];
   gLastClose = close[rates_total-2];

   int start = (prev_calculated <= 0) ? 0 : prev_calculated - 1;
   if(start < 0) start = 0;
   if(start > rates_total - 1) start = rates_total - 1;

   double off = _Point * 20.0;
   for(int k = start; k < rates_total; k++)
   {
      bufSH[k] = EMPTY_VALUE;
      bufSL[k] = EMPTY_VALUE;
      bufBuy[k] = EMPTY_VALUE;
      bufSell[k] = EMPTY_VALUE;
      if(InpShowSwings)
      {
         if(FindExact(gShI, gShN, k) >= 0) bufSH[k] = high[k] + off;
         if(FindExact(gSlI, gSlN, k) >= 0) bufSL[k] = low[k] - off;
      }
   }

   int b = rates_total - 2;   // last closed bar, signal is never repainted
   if(InpShowSignals && b >= 1)
   {
      double lastSH = (gShN > 0) ? gShP[gShN-1] : 0.0;
      double lastSL = (gSlN > 0) ? gSlP[gSlN-1] : 0.0;
      bool buyBreak  = (lastSH > 0.0 && close[b] > lastSH && close[b-1] <= lastSH);
      bool sellBreak = (lastSL > 0.0 && close[b] < lastSL && close[b-1] >= lastSL);
      if(buyBreak  && gStruct != -1) bufBuy[b]  = low[b] - off;
      if(sellBreak && gStruct !=  1) bufSell[b] = high[b] + off;

      if(InpUseBos)
      {
         if(gStruct == 1 && lastSL > 0.0 && close[b] < lastSL && close[b-1] >= lastSL)
            bufSell[b] = high[b] + off;
         if(gStruct == -1 && lastSH > 0.0 && close[b] > lastSH && close[b-1] <= lastSH)
            bufBuy[b] = low[b] - off;
      }

      if(InpAlerts && time[b] != gLastAlertTime && (bufBuy[b] != EMPTY_VALUE || bufSell[b] != EMPTY_VALUE))
      {
         Alert("EA2027-I02 ", _Symbol, " ", (bufBuy[b] != EMPTY_VALUE ? "BOS/continuation BUY" : "BOS/continuation SELL"));
         gLastAlertTime = time[b];
      }
   }

   if(InpShowLevels)
   {
      if(gShN > 0) UpdateLevelLine("EA2027_I02_SH", gShP[gShN-1], InpBearColor);
      else if(ObjectFind(0, "EA2027_I02_SH") >= 0) ObjectDelete(0, "EA2027_I02_SH");
      if(gSlN > 0) UpdateLevelLine("EA2027_I02_SL", gSlP[gSlN-1], InpBullColor);
      else if(ObjectFind(0, "EA2027_I02_SL") >= 0) ObjectDelete(0, "EA2027_I02_SL");
   }
   else
   {
      if(ObjectFind(0, "EA2027_I02_SH") >= 0) ObjectDelete(0, "EA2027_I02_SH");
      if(ObjectFind(0, "EA2027_I02_SL") >= 0) ObjectDelete(0, "EA2027_I02_SL");
   }

   UpdateDashboard();
   return(rates_total);
}
//+------------------------------------------------------------------+
