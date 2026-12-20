//+------------------------------------------------------------------+
//| TemplateEA - production skeleton for EA2027                       |
//| Copy with: powershell -File scripts\new-ea.ps1 -Name MyEA         |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

input group "Signal"
input int              InpFastMA  = 20;
input int              InpSlowMA  = 60;
input ENUM_TIMEFRAMES  InpTimeframe = PERIOD_CURRENT;

input group "Risk"
input int              InpAtrPeriod = 14;   // ATR averaging period
input double           InpSlAtr   = 2.0;    // SL as ATR multiplier
input double           InpTpAtr   = 4.0;    // TP as ATR multiplier
input double           InpRiskPct = 0.5;    // 0 = use fixed lot
input double           InpFixedLot = 0.10;
input int              InpMaxSpreadPoints = 200;

input group "Execution"
input ulong            InpMagic   = 20271220;
input int              InpDeviation = 20;
input bool             InpOnePosition = true;

CTrade trade;
int atrHandle = INVALID_HANDLE;
int fastHandle = INVALID_HANDLE;
int slowHandle = INVALID_HANDLE;
datetime lastBarTime = 0;

int OnInit()
{
   if(!EA_ValidateInputs(InpMaxSpreadPoints, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;
   if(InpFastMA <= 0 || InpSlowMA <= 0 || InpFastMA >= InpSlowMA)
   {
      Print("Invalid MA periods: fast must be > 0 and < slow");
      return INIT_PARAMETERS_INCORRECT;
   }

   atrHandle = iATR(_Symbol, InpTimeframe, InpAtrPeriod);
   fastHandle = iMA(_Symbol, InpTimeframe, InpFastMA, 0, MODE_EMA, PRICE_CLOSE);
   slowHandle = iMA(_Symbol, InpTimeframe, InpSlowMA, 0, MODE_EMA, PRICE_CLOSE);
   if(atrHandle == INVALID_HANDLE || fastHandle == INVALID_HANDLE || slowHandle == INVALID_HANDLE)
   {
      Print("Failed to create indicator handles");
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(atrHandle != INVALID_HANDLE) IndicatorRelease(atrHandle);
   if(fastHandle != INVALID_HANDLE) IndicatorRelease(fastHandle);
   if(slowHandle != INVALID_HANDLE) IndicatorRelease(slowHandle);
}

void OnTick()
{
   if(!EA_IsNewBar(_Symbol, InpTimeframe, lastBarTime)) return;

   if(EA_SpreadPoints(_Symbol) > InpMaxSpreadPoints)
   {
      Print("Spread filter: ", EA_SpreadPoints(_Symbol), " > ", InpMaxSpreadPoints);
      return;
   }

   if(InpOnePosition && EA_HasPosition(_Symbol, InpMagic)) return;

   double atr[1];
   if(CopyBuffer(atrHandle, 0, 1, 1, atr) != 1) return;
   double atrPoints = atr[0] / _Point;
   if(atrPoints <= 0.0) return;

   double slPoints = atrPoints * InpSlAtr;
   double tpPoints = atrPoints * InpTpAtr;
   if(!EA_ValidStops(_Symbol, slPoints, tpPoints)) return;

   double fast[2], slow[2];
   if(CopyBuffer(fastHandle, 0, 1, 2, fast) != 2) return;
   if(CopyBuffer(slowHandle, 0, 1, 2, slow) != 2) return;
   double fastNow = fast[0], fastPrev = fast[1];
   double slowNow = slow[0], slowPrev = slow[1];
   if(fastNow <= 0.0 || slowNow <= 0.0) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPoints)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   double sl = slPoints * _Point;
   double tp = tpPoints * _Point;
   bool buySignal  = (fastPrev <= slowPrev && fastNow > slowNow);
   bool sellSignal = (fastPrev >= slowPrev && fastNow < slowNow);

   if(buySignal)
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      bool done = trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price,
                                     price - sl, price + tp, "EA2027 buy");
      if(!done) Print("Buy failed: ", trade.ResultRetcodeDescription());
   }
   else if(sellSignal)
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      bool done = trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price,
                                     price + sl, price - tp, "EA2027 sell");
      if(!done) Print("Sell failed: ", trade.ResultRetcodeDescription());
   }
}
