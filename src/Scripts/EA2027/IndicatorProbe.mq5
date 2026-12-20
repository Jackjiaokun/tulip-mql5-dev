//+------------------------------------------------------------------+
//| EA2027 IndicatorProbe                                             |
//| Dumps one buffer of any custom indicator to Common\Files as CSV.   |
//| Run manually from the terminal Navigator: Scripts\EA2027.          |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

input group "Target"
input string InpIndicatorName = "EA2027\\EA2027_I01_MTF_TrendCompass"; // path under MQL5\Indicators, no extension
input ENUM_TIMEFRAMES InpTimeframe = PERIOD_H1;
input int    InpBuffer = 8;         // buffer index to dump (I01 score = 8)
input int    InpBars = 500;         // bars to export, newest first

input group "Output"
input string InpFileName = "indicator_probe.csv"; // written to Terminal Common\Files

//+------------------------------------------------------------------+
void OnStart()
{
   int handle = iCustom(_Symbol, InpTimeframe, InpIndicatorName);
   if(handle == INVALID_HANDLE)
   {
      Print("IndicatorProbe: iCustom failed for ", InpIndicatorName);
      return;
   }

   int available = BarsCalculated(handle);
   if(available <= 0)
   {
      Print("IndicatorProbe: indicator has no calculated bars yet");
      IndicatorRelease(handle);
      return;
   }
   int count = available;
   if(count > InpBars) count = InpBars;
   if(count < 1) count = 1;

   double values[];
   if(CopyBuffer(handle, InpBuffer, 0, count, values) != count)
   {
      Print("IndicatorProbe: CopyBuffer failed for buffer ", IntegerToString(InpBuffer));
      IndicatorRelease(handle);
      return;
   }
   ArraySetAsSeries(values, true);   // index 0 = current bar

   int file = FileOpen(InpFileName, FILE_WRITE | FILE_CSV | FILE_COMMON);
   if(file == INVALID_HANDLE)
   {
      Print("IndicatorProbe: FileOpen failed, error=", IntegerToString(GetLastError()));
      IndicatorRelease(handle);
      return;
   }
   FileWrite(file, "time", "value");

   int nonEmpty = 0;
   double minValue = DBL_MAX, maxValue = -DBL_MAX;
   for(int i = 0; i < count; i++)
   {
      double v = values[i];
      bool filled = (v != EMPTY_VALUE && MathIsValidNumber(v));
      if(filled)
      {
         nonEmpty++;
         if(v < minValue) minValue = v;
         if(v > maxValue) maxValue = v;
      }
      datetime t = iTime(_Symbol, InpTimeframe, i);
      FileWrite(file, TimeToString(t, TIME_DATE | TIME_MINUTES), DoubleToString(v, _Digits));
   }
   FileClose(file);
   IndicatorRelease(handle);

   if(nonEmpty > 0)
      Print("IndicatorProbe: ", IntegerToString(count), " bars, ", IntegerToString(nonEmpty),
            " filled, min=", DoubleToString(minValue, 4), " max=", DoubleToString(maxValue, 4));
   else
      Print("IndicatorProbe: ", IntegerToString(count), " bars, but buffer ", IntegerToString(InpBuffer), " is empty");
   Print("IndicatorProbe: CSV written to Common\\Files\\", InpFileName);
}
//+------------------------------------------------------------------+
