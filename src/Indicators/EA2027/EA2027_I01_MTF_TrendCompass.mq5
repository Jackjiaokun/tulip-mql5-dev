//+------------------------------------------------------------------+
//| EA2027-I01 MTF Trend Compass                                      |
//| Serial: EA2027-I01 | Version: 1.00                                |
//| H4 trend -> H1 signal -> M15 trigger confluence indicator.        |
//| All states are taken from CLOSED bars of their own timeframe:     |
//| no repainting, no future leakage into the plotted bar.            |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict
#property indicator_chart_window
#property indicator_buffers 9
#property indicator_plots   6

enum ENUM_I01_MODE
{
   I01_MODE_BOTH = 0,   // Ichimoku AND Donchian must agree
   I01_MODE_DONCH,      // Donchian breakout only
   I01_MODE_ICHI        // Ichimoku cloud breakout only
};

input group "H4 - trend"
input ENUM_TIMEFRAMES InpH4TF       = PERIOD_H4;
input int             InpH4Ema      = 200;
input int             InpH4Donch    = 20;

input group "H1 - signal"
input ENUM_TIMEFRAMES InpSignalTF   = PERIOD_H1;
input ENUM_I01_MODE   InpSignalMode = I01_MODE_BOTH;
input int             InpDonchPeriod= 15;
input int             InpTenkan     = 9;
input int             InpKijun      = 26;
input int             InpSenkouB    = 52;
input int             InpAdxPeriod  = 14;
input double          InpAdxMin     = 20.0;
input bool            InpUseAdxFilter = true;
input int             InpAtrPeriod  = 14;

input group "M15 - trigger"
input ENUM_TIMEFRAMES InpEntryTF    = PERIOD_M15;
input int             InpEntryEma   = 20;

input group "Display"
input bool            InpShowChannel= true;
input bool            InpShowArrows = true;
input bool            InpShowDashboard = true;
input int             InpMinScore   = 75;       // 0-100, arrow when score >= this
input bool            InpAlerts     = false;
input color           InpBullColor  = clrTomato;
input color           InpBearColor  = clrSeaGreen;
input color           InpNeutralColor = clrSilver;

//+------------------------------------------------------------------+
double bufUp[], bufUpColor[], bufMid[], bufMidColor[], bufLow[], bufLowColor[];
double bufBuy[], bufSell[], bufScore[];

int hH4Ema = INVALID_HANDLE;
int hAdx   = INVALID_HANDLE;
int hAtr   = INVALID_HANDLE;
int hM15Ema= INVALID_HANDLE;

datetime gLastH1 = 0, gLastH4 = 0, gLastM15 = 0;
bool     gCacheReady = false;
datetime gDashBar = 0;
datetime gLastAlertTime = 0;

datetime gT4[];  int gD4[];  int gN4 = 0;
datetime gT1[];  int gS1[];  int gN1 = 0;
double   gU1[], gL1[], gM1[], gAdx1[], gAtr1[];
datetime gT15[]; int gD15[]; int gN15 = 0;

datetime aH4T[]; double aH4H[], aH4L[], aH4C[], aH4E[];
datetime aH1T[]; double aH1H[], aH1L[], aH1C[], aAdxRaw[], aAtrRaw[];
datetime a15T[]; double a15C[], a15E[];
double   aT[], aK[], aSA[], aSB[];

//+------------------------------------------------------------------+
double MaxInRange(const double &arr[], int from, int to)
{
   double v = -DBL_MAX;
   for(int i = from; i <= to; i++)
      if(arr[i] > v) v = arr[i];
   return v;
}

//+------------------------------------------------------------------+
double MinInRange(const double &arr[], int from, int to)
{
   double v = DBL_MAX;
   for(int i = from; i <= to; i++)
      if(arr[i] < v) v = arr[i];
   return v;
}

//+------------------------------------------------------------------+
int FindLastLe(const datetime &arr[], int n, datetime t)
{
   if(n <= 0) return -1;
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
int H4DirectionAt(const double &ema[], int i)
{
   if(i < 3 || i <= InpH4Donch) return 0;
   bool up = (aH4C[i] > ema[i] && ema[i] > ema[i-3]);
   bool dn = (aH4C[i] < ema[i] && ema[i] < ema[i-3]);
   if(up && aH4C[i] > MaxInRange(aH4H, i-InpH4Donch, i-1)) return 2;
   if(dn && aH4C[i] < MinInRange(aH4L, i-InpH4Donch, i-1)) return -2;
   if(up) return 1;
   if(dn) return -1;
   return 0;
}

//+------------------------------------------------------------------+
int H4Score(int dir)
{
   if(dir >= 2 || dir <= -2) return 25;
   if(dir != 0) return 15;
   return 0;
}

//+------------------------------------------------------------------+
bool BuildMTF()
{
   datetime t1[1], t4[1], t15[1];
   if(CopyTime(_Symbol, InpSignalTF, 0, 1, t1) != 1) return false;
   if(CopyTime(_Symbol, InpH4TF,     0, 1, t4) != 1) return false;
   if(CopyTime(_Symbol, InpEntryTF,  0, 1, t15) != 1) return false;
   if(gCacheReady && t1[0] == gLastH1 && t4[0] == gLastH4 && t15[0] == gLastM15)
      return true;

   // ---- H4 trend states ----
   int n = CopyTime(_Symbol, InpH4TF, 0, 0, aH4T);
   if(n < InpH4Ema + InpH4Donch + 5) return false;
   if(CopyHigh(_Symbol, InpH4TF, 0, 0, aH4H) != n) return false;
   if(CopyLow(_Symbol,  InpH4TF, 0, 0, aH4L) != n) return false;
   if(CopyClose(_Symbol,InpH4TF, 0, 0, aH4C) != n) return false;
   if(CopyBuffer(hH4Ema, 0, 0, 0, aH4E) != n) return false;
   ArraySetAsSeries(aH4T, false); ArraySetAsSeries(aH4H, false);
   ArraySetAsSeries(aH4L, false); ArraySetAsSeries(aH4C, false);
   ArraySetAsSeries(aH4E, false);

   int cnt = n - 1;
   ArrayResize(gT4, cnt); ArrayResize(gD4, cnt);
   for(int i = 0; i < cnt; i++)
   {
      gT4[i] = aH4T[i+1];   // time when bar i became closed
      gD4[i] = H4DirectionAt(aH4E, i);
   }
   gN4 = cnt;

   // ---- H1 signal states ----
   n = CopyTime(_Symbol, InpSignalTF, 0, 0, aH1T);
   if(n < InpKijun + InpSenkouB + InpDonchPeriod + 5) return false;
   if(CopyHigh(_Symbol,  InpSignalTF, 0, 0, aH1H) != n) return false;
   if(CopyLow(_Symbol,   InpSignalTF, 0, 0, aH1L) != n) return false;
   if(CopyClose(_Symbol, InpSignalTF, 0, 0, aH1C) != n) return false;
   if(CopyBuffer(hAdx, 0, 0, 0, aAdxRaw) != n) return false;
   if(CopyBuffer(hAtr, 0, 0, 0, aAtrRaw) != n) return false;
   ArraySetAsSeries(aH1T, false); ArraySetAsSeries(aH1H, false);
   ArraySetAsSeries(aH1L, false); ArraySetAsSeries(aH1C, false);
   ArraySetAsSeries(aAdxRaw, false); ArraySetAsSeries(aAtrRaw, false);

   ArrayResize(aT, n); ArrayResize(aK, n);
   ArrayResize(aSA, n); ArrayResize(aSB, n);
   for(int i = 0; i < n; i++)
   {
      int e1 = i + InpTenkan - 1;     if(e1 > n-1) e1 = n-1;
      int e2 = i + InpKijun - 1;      if(e2 > n-1) e2 = n-1;
      int e3 = i + InpSenkouB - 1;    if(e3 > n-1) e3 = n-1;
      aT[i]  = (MaxInRange(aH1H, i, e1) + MinInRange(aH1L, i, e1)) / 2.0;
      aK[i]  = (MaxInRange(aH1H, i, e2) + MinInRange(aH1L, i, e2)) / 2.0;
      aSA[i] = (aT[i] + aK[i]) / 2.0;
      aSB[i] = (MaxInRange(aH1H, i, e3) + MinInRange(aH1L, i, e3)) / 2.0;
   }

   cnt = n - 1;
   ArrayResize(gT1, cnt); ArrayResize(gS1, cnt);
   ArrayResize(gU1, cnt); ArrayResize(gL1, cnt); ArrayResize(gM1, cnt);
   ArrayResize(gAdx1, cnt); ArrayResize(gAtr1, cnt);
   for(int i = 0; i < cnt; i++)
   {
      gT1[i] = aH1T[i+1];
      bool donBull = false, donBear = false;
      bool ichiBull = false, ichiBear = false;
      double hh = aH1H[i], ll = aH1L[i];
      if(i >= InpDonchPeriod)
      {
         hh = MaxInRange(aH1H, i-InpDonchPeriod, i-1);
         ll = MinInRange(aH1L, i-InpDonchPeriod, i-1);
         donBull = (aH1C[i] > hh);
         donBear = (aH1C[i] < ll);
      }
      int disp = InpKijun;
      if(i + disp < n)
      {
         double cloudTop = MathMax(aSA[i+disp], aSB[i+disp]);
         double cloudBot = MathMin(aSA[i+disp], aSB[i+disp]);
         ichiBull = (aH1C[i] > cloudTop && aT[i] > aK[i]);
         ichiBear = (aH1C[i] < cloudBot && aT[i] < aK[i]);
      }
      int sig = 0;
      if(InpSignalMode == I01_MODE_DONCH)
      {
         if(donBull) sig = 1; else if(donBear) sig = -1;
      }
      else if(InpSignalMode == I01_MODE_ICHI)
      {
         if(ichiBull) sig = 1; else if(ichiBear) sig = -1;
      }
      else
      {
         if(donBull && ichiBull) sig = 1;
         else if(donBear && ichiBear) sig = -1;
      }
      gS1[i]   = sig;
      gU1[i]   = hh;
      gL1[i]   = ll;
      gM1[i]   = (hh + ll) / 2.0;
      gAdx1[i] = aAdxRaw[i];
      gAtr1[i] = aAtrRaw[i];
   }
   gN1 = cnt;

   // ---- M15 trigger states ----
   n = CopyTime(_Symbol, InpEntryTF, 0, 0, a15T);
   if(n < InpEntryEma + 5) return false;
   if(CopyClose(_Symbol, InpEntryTF, 0, 0, a15C) != n) return false;
   if(CopyBuffer(hM15Ema, 0, 0, 0, a15E) != n) return false;
   ArraySetAsSeries(a15T, false); ArraySetAsSeries(a15C, false);
   ArraySetAsSeries(a15E, false);

   cnt = n - 1;
   ArrayResize(gT15, cnt); ArrayResize(gD15, cnt);
   for(int i = 0; i < cnt; i++)
   {
      gT15[i] = a15T[i+1];
      int dir = 0;
      if(i >= 3)
      {
         bool up = (a15C[i] > a15E[i] && a15E[i] > a15E[i-3]);
         bool dn = (a15C[i] < a15E[i] && a15E[i] < a15E[i-3]);
         if(up) dir = 1; else if(dn) dir = -1;
      }
      gD15[i] = dir;
   }
   gN15 = cnt;

   gLastH1 = t1[0]; gLastH4 = t4[0]; gLastM15 = t15[0];
   gCacheReady = true;
   return true;
}

//+------------------------------------------------------------------+
void SetLabel(int row, string text, color clr)
{
   string name = "EA2027_I01_L" + IntegerToString(row);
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
string TrendText(int d)
{
   if(d >= 2) return "BULL++ (breakout)";
   if(d == 1) return "BULL (EMA up)";
   if(d <= -2) return "BEAR++ (breakout)";
   if(d == -1) return "BEAR (EMA down)";
   return "NEUTRAL";
}

//+------------------------------------------------------------------+
void UpdateDashboard(datetime t)
{
   if(!InpShowDashboard || t == gDashBar) return;
   gDashBar = t;

   int i4 = FindLastLe(gT4, gN4, t);
   int i1 = FindLastLe(gT1, gN1, t);
   int i15 = FindLastLe(gT15, gN15, t);
   int d4 = (i4 >= 0) ? gD4[i4] : 0;
   int s1 = (i1 >= 0) ? gS1[i1] : 0;
   int d15 = (i15 >= 0) ? gD15[i15] : 0;
   double adx = (i1 >= 0) ? gAdx1[i1] : 0.0;
   double atr = (i1 >= 0) ? gAtr1[i1] : 0.0;

   int longScore = 0, shortScore = 0;
   if(d4 > 0) longScore += H4Score(d4); else if(d4 < 0) shortScore += H4Score(-d4);
   if(s1 > 0) longScore += 25; else if(s1 < 0) shortScore += 25;
   if(d15 > 0) longScore += 25; else if(d15 < 0) shortScore += 25;
   if((!InpUseAdxFilter || adx >= InpAdxMin) && s1 != 0)
   {
      if(s1 > 0) longScore += 25; else shortScore += 25;
   }
   int score = (longScore > shortScore) ? longScore : shortScore;
   color biasColor = InpNeutralColor;
   if(longScore > shortScore) biasColor = InpBullColor;
   else if(shortScore > longScore) biasColor = InpBearColor;

   SetLabel(0, "EA2027-I01  MTF TREND COMPASS", InpNeutralColor);
   SetLabel(1, EnumToString(InpH4TF) + " -> " + EnumToString(InpSignalTF) + " -> " + EnumToString(InpEntryTF), InpNeutralColor);
   SetLabel(2, "H4 TREND : " + TrendText(d4), (d4 > 0 ? InpBullColor : (d4 < 0 ? InpBearColor : InpNeutralColor)));
   SetLabel(3, "H1 SIGNAL: " + (s1 > 0 ? "BULL" : (s1 < 0 ? "BEAR" : "NONE")), (s1 > 0 ? InpBullColor : (s1 < 0 ? InpBearColor : InpNeutralColor)));
   SetLabel(4, "M15 TRIG : " + (d15 > 0 ? "EMA20 UP" : (d15 < 0 ? "EMA20 DOWN" : "WAIT")), (d15 > 0 ? InpBullColor : (d15 < 0 ? InpBearColor : InpNeutralColor)));
   SetLabel(5, "ADX(" + IntegerToString(InpAdxPeriod) + ")   : " + DoubleToString(adx, 1) + (adx >= InpAdxMin ? "  trend" : "  range"), InpNeutralColor);
   SetLabel(6, "ATR(" + IntegerToString(InpAtrPeriod) + ")   : " + DoubleToString(atr / _Point, 1) + " pts", InpNeutralColor);
   SetLabel(7, "SCORE    : " + IntegerToString(score) + " / 100", biasColor);
   if(i1 >= 0)
      SetLabel(8, "CHANNEL  : " + DoubleToString(gU1[i1], _Digits) + " / " + DoubleToString(gM1[i1], _Digits) + " / " + DoubleToString(gL1[i1], _Digits), InpNeutralColor);
   else
      SetLabel(8, "CHANNEL  : --", InpNeutralColor);
   SetLabel(9, "RULE     : score >= " + IntegerToString(InpMinScore) + " and bias == signal", InpNeutralColor);

   ChartRedraw();
}

//+------------------------------------------------------------------+
int OnInit()
{
   if(InpH4Ema < 2 || InpH4Donch < 2 || InpDonchPeriod < 2 || InpTenkan < 1 ||
      InpKijun < 1 || InpSenkouB < 1 || InpAdxPeriod < 1 || InpAtrPeriod < 1 ||
      InpEntryEma < 1 || InpMinScore < 0 || InpMinScore > 100 || InpAdxMin < 0.0)
      return INIT_PARAMETERS_INCORRECT;

   hH4Ema  = iMA(_Symbol, InpH4TF, InpH4Ema, 0, MODE_EMA, PRICE_CLOSE);
   hAdx    = iADX(_Symbol, InpSignalTF, InpAdxPeriod);
   hAtr    = iATR(_Symbol, InpSignalTF, InpAtrPeriod);
   hM15Ema = iMA(_Symbol, InpEntryTF, InpEntryEma, 0, MODE_EMA, PRICE_CLOSE);
   if(hH4Ema == INVALID_HANDLE || hAdx == INVALID_HANDLE ||
      hAtr == INVALID_HANDLE || hM15Ema == INVALID_HANDLE)
   {
      Print("EA2027-I01: failed to create indicator handles");
      return INIT_FAILED;
   }

   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);
   IndicatorSetString(INDICATOR_SHORTNAME, "EA2027-I01 MTF Compass");

   SetIndexBuffer(0, bufUp, INDICATOR_DATA);
   SetIndexBuffer(1, bufUpColor, INDICATOR_COLOR_INDEX);
   SetIndexBuffer(2, bufMid, INDICATOR_DATA);
   SetIndexBuffer(3, bufMidColor, INDICATOR_COLOR_INDEX);
   SetIndexBuffer(4, bufLow, INDICATOR_DATA);
   SetIndexBuffer(5, bufLowColor, INDICATOR_COLOR_INDEX);
   SetIndexBuffer(6, bufBuy, INDICATOR_DATA);
   SetIndexBuffer(7, bufSell, INDICATOR_DATA);
   SetIndexBuffer(8, bufScore, INDICATOR_DATA);

   for(int p = 0; p < 3; p++)
   {
      PlotIndexSetInteger(p, PLOT_DRAW_TYPE, DRAW_LINE);
      PlotIndexSetString(p, PLOT_LABEL, "Channel " + IntegerToString(p+1));
      PlotIndexSetInteger(p, PLOT_LINE_WIDTH, 1);
      PlotIndexSetInteger(p, PLOT_COLOR_INDEXES, 3);
      PlotIndexSetInteger(p, PLOT_LINE_COLOR, 0, InpNeutralColor);
      PlotIndexSetInteger(p, PLOT_LINE_COLOR, 1, InpBullColor);
      PlotIndexSetInteger(p, PLOT_LINE_COLOR, 2, InpBearColor);
      PlotIndexSetDouble(p, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   }
   PlotIndexSetInteger(3, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(3, PLOT_ARROW, 233);
   PlotIndexSetString(3, PLOT_LABEL, "BUY signal");
   PlotIndexSetDouble(3, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetInteger(4, PLOT_DRAW_TYPE, DRAW_ARROW);
   PlotIndexSetInteger(4, PLOT_ARROW, 234);
   PlotIndexSetString(4, PLOT_LABEL, "SELL signal");
   PlotIndexSetDouble(4, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetInteger(5, PLOT_DRAW_TYPE, DRAW_NONE);
   PlotIndexSetString(5, PLOT_LABEL, "SCORE 0-100");

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(hH4Ema  != INVALID_HANDLE) IndicatorRelease(hH4Ema);
   if(hAdx    != INVALID_HANDLE) IndicatorRelease(hAdx);
   if(hAtr    != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hM15Ema != INVALID_HANDLE) IndicatorRelease(hM15Ema);
   for(int r = 0; r <= 9; r++)
   {
      string name = "EA2027_I01_L" + IntegerToString(r);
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
   if(rates_total <= 0) return 0;
   if(!BuildMTF()) return 0;

   ArraySetAsSeries(time, false);
   ArraySetAsSeries(high, false);
   ArraySetAsSeries(low, false);

   int start = (prev_calculated <= 0) ? 0 : prev_calculated - 1;
   if(start < 0) start = 0;
   if(start >= rates_total) start = rates_total - 1;

   int prevQual = 0;
   if(start > 0)
   {
      if(bufBuy[start-1] != EMPTY_VALUE) prevQual = 1;
      else if(bufSell[start-1] != EMPTY_VALUE) prevQual = -1;
   }
   int lastH1Idx = -999;

   for(int k = start; k < rates_total; k++)
   {
      datetime t = time[k];
      int i4  = FindLastLe(gT4,  gN4,  t);
      int i1  = FindLastLe(gT1,  gN1,  t);
      int i15 = FindLastLe(gT15, gN15, t);
      int d4  = (i4  >= 0) ? gD4[i4]  : 0;
      int s1  = (i1  >= 0) ? gS1[i1]  : 0;
      int d15 = (i15 >= 0) ? gD15[i15] : 0;
      double adx = (i1 >= 0) ? gAdx1[i1] : 0.0;
      double atr = (i1 >= 0) ? gAtr1[i1] : 0.0;

      int longScore = 0, shortScore = 0;
      if(d4 > 0) longScore += H4Score(d4);
      else if(d4 < 0) shortScore += H4Score(-d4);
      if(s1 > 0) longScore += 25; else if(s1 < 0) shortScore += 25;
      if(d15 > 0) longScore += 25; else if(d15 < 0) shortScore += 25;
      if((!InpUseAdxFilter || adx >= InpAdxMin) && s1 != 0)
      {
         if(s1 > 0) longScore += 25; else shortScore += 25;
      }
      int score = (longScore > shortScore) ? longScore : shortScore;
      int bias = 0;
      if(longScore > shortScore) bias = 1;
      else if(shortScore > longScore) bias = -1;

      int ci = (d4 > 0) ? 1 : ((d4 < 0) ? 2 : 0);
      bufUpColor[k] = ci;
      bufMidColor[k] = ci;
      bufLowColor[k] = ci;
      if(i1 >= 0 && InpShowChannel)
      {
         bufUp[k]  = gU1[i1];
         bufMid[k] = gM1[i1];
         bufLow[k] = gL1[i1];
      }
      else
      {
         bufUp[k] = EMPTY_VALUE;
         bufMid[k] = EMPTY_VALUE;
         bufLow[k] = EMPTY_VALUE;
      }

      bufScore[k] = score;
      bufBuy[k]  = EMPTY_VALUE;
      bufSell[k] = EMPTY_VALUE;

      if(i1 != lastH1Idx) { lastH1Idx = i1; prevQual = 0; }
      if(InpShowArrows && s1 != 0 && score >= InpMinScore && bias == s1 && prevQual != s1)
      {
         double off = atr * 0.3;
         if(off < _Point * 20.0) off = _Point * 20.0;
         if(s1 > 0)
         {
            bufBuy[k] = low[k] - off;
            prevQual = 1;
            if(InpAlerts && k == rates_total - 1 && gLastAlertTime != t)
            {
               Alert("EA2027-I01 BUY  ", _Symbol, "  score=", IntegerToString(score));
               gLastAlertTime = t;
            }
         }
         else
         {
            bufSell[k] = high[k] + off;
            prevQual = -1;
            if(InpAlerts && k == rates_total - 1 && gLastAlertTime != t)
            {
               Alert("EA2027-I01 SELL  ", _Symbol, "  score=", IntegerToString(score));
               gLastAlertTime = t;
            }
         }
      }
   }

   if(InpShowDashboard) UpdateDashboard(time[rates_total-1]);
   return(rates_total);
}
//+------------------------------------------------------------------+
