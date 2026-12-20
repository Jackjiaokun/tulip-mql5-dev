//+------------------------------------------------------------------+
//| EA2027-G12 GoldTripleStrategy                                     |
//| Serial: EA2027-G12 | Version: 1.00                               |
//| 3 sub-strategies (Ichimoku / Donchian / EMA pullback), 3 timeframes|
//| H4 direction + H1 signal + M15 entry confirm. Long bias.          |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";   // comma separated symbol substrings, no spaces

input group "Multi-Timeframe"
input int    InpMinVotes = 2;                   // min sub-strategy votes (1=any, 2=confluence, 3=all) — 2 is final
input bool   InpH4Direction = true;             // H4 EMA200 sets allowed direction
input int    InpH4EmaPeriod = 200;
input bool   InpUseM15Confirm = true;           // require M15 confirmation bar before entry
input int    InpM15ConfirmMode = 0;             // 0 = close above prior M15 high (long) / below low (short)

input group "Sub 1: Ichimoku (H1)"
input bool   InpEnableIchimoku = true;
input int    InpTenkan = 9;
input int    InpKijun  = 26;
input int    InpSenkou = 52;

input group "Sub 2: Donchian (H1)"
input bool   InpEnableDonchian = true;
input int    InpDonchianPeriod = 15;

input group "Sub 3: EMA Pullback (H1)"
input bool   InpEnablePullback = true;
input int    InpPullbackEma = 20;               // pullback to this H1 EMA
input double InpPullbackPoints = 30;            // max distance from EMA in points

input group "Risk"
input bool   InpAllowLong  = true;
input bool   InpAllowShort = false;             // long bias: gold shorts are negative expectancy
input double InpRiskPct = 1.0;                  // 0 = use InpFixedLot
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 5.0;          // 0 = disabled
input int    InpMaxTradesPerDay = 10;           // 0 = disabled

input group "Management"
input int    InpAtrPeriod = 14;
input double InpSlAtr = 2.0;
input double InpTpAtr = 6.0;
input double InpChandelierAtr = 3.0;
input int    InpChandelierLookback = 10;
input ulong  InpMagic = 20271231;
input int    InpDeviation = 30;

CTrade trade;
int hIchi = INVALID_HANDLE;
int hH4Ema = INVALID_HANDLE;
int hPullEma = INVALID_HANDLE;
int hAtr = INVALID_HANDLE;
datetime lastBar = 0;

//+------------------------------------------------------------------+
bool IsAllowedSymbol()
{
   if(InpSymbolWhitelist == "") return true;
   string parts[];
   int n = StringSplit(InpSymbolWhitelist, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string s = parts[i];
      while(StringLen(s) > 0 && StringGetCharacter(s, 0) == ' ') s = StringSubstr(s, 1);
      while(StringLen(s) > 0 && StringGetCharacter(s, StringLen(s) - 1) == ' ')
         s = StringSubstr(s, 0, StringLen(s) - 1);
      if(s == "") continue;
      if(StringFind(_Symbol, s) >= 0) return true;
   }
   return false;
}

//+------------------------------------------------------------------+
int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-G12 GoldTripleStrategy: symbol '", _Symbol, "' not in whitelist '", InpSymbolWhitelist, "'");
      return INIT_FAILED;
   }
   if(!EA_ValidateInputs(0, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;
   if(InpMinVotes < 1 || InpMinVotes > 3 ||
      InpAtrPeriod <= 0 || InpChandelierLookback < 1 || InpH4EmaPeriod <= 0 ||
      InpTenkan <= 0 || InpKijun <= 0 || InpSenkou <= 0 || InpDonchianPeriod < 2 ||
      InpPullbackEma <= 0 || InpTpAtr <= InpSlAtr || InpChandelierAtr <= 0.0)
   {
      Print("Invalid indicator/risk parameters");
      return INIT_PARAMETERS_INCORRECT;
   }

   hAtr = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hH4Ema = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hPullEma = iMA(_Symbol, PERIOD_H1, InpPullbackEma, 0, MODE_EMA, PRICE_CLOSE);
   if(InpEnableIchimoku)
      hIchi = iIchimoku(_Symbol, PERIOD_H1, InpTenkan, InpKijun, InpSenkou);
   if(hAtr == INVALID_HANDLE || hH4Ema == INVALID_HANDLE || hPullEma == INVALID_HANDLE ||
      (InpEnableIchimoku && hIchi == INVALID_HANDLE))
   {
      Print("Failed to create indicator handles");
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(hIchi != INVALID_HANDLE) IndicatorRelease(hIchi);
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hH4Ema != INVALID_HANDLE) IndicatorRelease(hH4Ema);
   if(hPullEma != INVALID_HANDLE) IndicatorRelease(hPullEma);
}

//+------------------------------------------------------------------+
double AtrPoints()
{
   double atr[1];
   if(CopyBuffer(hAtr, 0, 1, 1, atr) != 1) return 0.0;
   return atr[0] / _Point;
}

//+------------------------------------------------------------------+
bool H4Bull()
{
   double ema[1];
   if(CopyBuffer(hH4Ema, 0, 1, 1, ema) != 1) return false;
   return (iClose(_Symbol, PERIOD_H4, 1) > ema[0]);
}

//+------------------------------------------------------------------+
bool H4Bear()
{
   double ema[1];
   if(CopyBuffer(hH4Ema, 0, 1, 1, ema) != 1) return false;
   return (iClose(_Symbol, PERIOD_H4, 1) < ema[0]);
}

//+------------------------------------------------------------------+
bool CloudBounds(const int shift, double &top, double &bottom)
{
   double a[1], b[1];
   if(CopyBuffer(hIchi, 2, shift, 1, a) != 1) return false;
   if(CopyBuffer(hIchi, 3, shift, 1, b) != 1) return false;
   top    = MathMax(a[0], b[0]);
   bottom = MathMin(a[0], b[0]);
   return (top > bottom);
}

//+------------------------------------------------------------------+
bool DailyGuardOK()
{
   double dayProfit = 0.0;
   int dayCount = 0;
   EA_DayStats(_Symbol, InpMagic, dayProfit, dayCount);
   if(InpMaxTradesPerDay > 0 && dayCount >= InpMaxTradesPerDay) return false;
   if(InpMaxDailyLossPct > 0.0)
   {
      double balance = AccountInfoDouble(ACCOUNT_BALANCE);
      if(dayProfit <= -balance * InpMaxDailyLossPct / 100.0) return false;
   }
   return true;
}

//+------------------------------------------------------------------+
void ManagePositions()
{
   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;
   double trailPoints = atrPts * InpChandelierAtr;

   CPositionInfo pos;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;

      double newSL = 0.0;
      double sl = pos.StopLoss();
      if(pos.Type() == POSITION_TYPE_BUY)
      {
         double hi = 0.0;
         for(int b = 0; b < InpChandelierLookback; b++)
         {
            double h = iHigh(_Symbol, PERIOD_H1, b);
            if(hi == 0.0 || h > hi) hi = h;
         }
         newSL = hi - trailPoints * _Point;
         if(newSL <= sl) continue;
      }
      else if(pos.Type() == POSITION_TYPE_SELL)
      {
         double lo = 0.0;
         for(int b = 0; b < InpChandelierLookback; b++)
         {
            double l = iLow(_Symbol, PERIOD_H1, b);
            if(lo == 0.0 || l < lo) lo = l;
         }
         newSL = lo + trailPoints * _Point;
         if(sl > 0.0 && newSL >= sl) continue;
      }
      if(newSL > 0.0 && MathAbs(newSL - sl) > _Point)
      {
         if(!trade.PositionModify(_Symbol, newSL, pos.TakeProfit()))
            Print("PositionModify failed: ", trade.ResultRetcodeDescription());
      }
   }
}

//+------------------------------------------------------------------+
bool IchimokuSignal(bool &buy, bool &sell)
{
   buy = false; sell = false;
   if(!InpEnableIchimoku) return false;
   double top1, bottom1, top2, bottom2;
   if(!CloudBounds(1, top1, bottom1) || !CloudBounds(2, top2, bottom2)) return false;
   double close1 = iClose(_Symbol, PERIOD_H1, 1);
   double close2 = iClose(_Symbol, PERIOD_H1, 2);
   bool breakUp   = (close2 <= top2 && close1 > top1);
   bool breakDown = (close2 >= bottom2 && close1 < bottom1);
   double t[1], k[1];
   if(CopyBuffer(hIchi, 0, 1, 1, t) != 1 || CopyBuffer(hIchi, 1, 1, 1, k) != 1) return false;
   buy  = breakUp   && (t[0] > k[0]);
   sell = breakDown && (t[0] < k[0]);
   return (buy || sell);
}

//+------------------------------------------------------------------+
bool DonchianSignal(bool &buy, bool &sell)
{
   buy = false; sell = false;
   if(!InpEnableDonchian) return false;
   double hi = 0.0, lo = 0.0;
   for(int i = 2; i <= InpDonchianPeriod + 1; i++)
   {
      double h = iHigh(_Symbol, PERIOD_H1, i);
      double l = iLow(_Symbol, PERIOD_H1, i);
      if(hi == 0.0 || h > hi) hi = h;
      if(lo == 0.0 || l < lo) lo = l;
   }
   double close = iClose(_Symbol, PERIOD_H1, 1);
   buy  = (close > hi);
   sell = (close < lo);
   return (buy || sell);
}

//+------------------------------------------------------------------+
bool PullbackSignal(bool &buy, bool &sell)
{
   buy = false; sell = false;
   if(!InpEnablePullback) return false;
   double ema[1];
   if(CopyBuffer(hPullEma, 0, 1, 1, ema) != 1) return false;
   double close = iClose(_Symbol, PERIOD_H1, 1);
   double prev  = iClose(_Symbol, PERIOD_H1, 2);
   double pull = InpPullbackPoints * _Point;
   // Buy: dipped near EMA from above, closed back above and higher than prior bar.
   buy  = (close <= ema[0] + pull && close > ema[0] && close > prev);
   // Sell: rallied near EMA from below, closed back below and lower than prior bar.
   sell = (close >= ema[0] - pull && close < ema[0] && close < prev);
   return (buy || sell);
}

//+------------------------------------------------------------------+
// M15 confirmation: last completed M15 bar must be bullish (long) / bearish (short).
bool M15Confirm(const bool buy)
{
   if(!InpUseM15Confirm) return true;
   if(InpM15ConfirmMode == 0)
   {
      double c1 = iClose(_Symbol, PERIOD_M15, 1);
      double c2 = iClose(_Symbol, PERIOD_M15, 2);
      return buy ? (c1 > c2) : (c1 < c2);
   }
   return true;
}

//+------------------------------------------------------------------+
void OnTick()
{
   ManagePositions();

   if(!EA_IsNewBar(_Symbol, PERIOD_H1, lastBar)) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;
   if(!DailyGuardOK()) return;

   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;

   // Vote from each enabled sub-strategy; require InpMinVotes agreeing on direction.
   int buyVotes = 0, sellVotes = 0;
   bool sBuy, sSell;
   if(IchimokuSignal(sBuy, sSell))  { if(sBuy) buyVotes++; if(sSell) sellVotes++; }
   if(DonchianSignal(sBuy, sSell))  { if(sBuy) buyVotes++; if(sSell) sellVotes++; }
   if(PullbackSignal(sBuy, sSell))  { if(sBuy) buyVotes++; if(sSell) sellVotes++; }

   bool buy  = (buyVotes  >= InpMinVotes);
   bool sell = (sellVotes >= InpMinVotes);

   if(InpH4Direction)
   {
      if(buy && !H4Bull()) buy = false;
      if(sell && !H4Bear()) sell = false;
   }
   if(InpAllowLong == false) buy = false;
   if(InpAllowShort == false) sell = false;
   if(!buy && !sell) return;

   if(buy && !M15Confirm(true)) return;
   if(sell && !M15Confirm(false)) return;

   double slPts = atrPts * InpSlAtr;
   double tpPts = atrPts * InpTpAtr;
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPts)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   if(buy)
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price,
                             price - slPts * _Point, price + tpPts * _Point, "EA2027-G12 buy"))
         Print("Buy failed: ", trade.ResultRetcodeDescription());
   }
   else
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price,
                             price + slPts * _Point, price - tpPts * _Point, "EA2027-G12 sell"))
         Print("Sell failed: ", trade.ResultRetcodeDescription());
   }
}
//+------------------------------------------------------------------+
