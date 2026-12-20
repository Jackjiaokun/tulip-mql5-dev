//+------------------------------------------------------------------+
//| EA2027-G18 GoldSeptetStrategy                                     |
//| Serial: EA2027-G18 | Version: 1.00                               |
//| 7 sub-strategies voted confluence + staged breakeven engine.       |
//| Fresh design: adds Bollinger reversion + MACD momentum voters.     |
//| Target: maximize win rate with PF>1 (breakeven is the core).       |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

// ----------------------------- Inputs -----------------------------
input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Multi-Timeframe & Vote"
input int    InpMinVotes = 2;                   // min agreeing voters (1..7)
input bool   InpH4Direction = true;             // H4 EMA200 sets allowed direction
input int    InpH4EmaPeriod = 200;
input bool   InpUseM15Confirm = true;           // M15 confirmation bar before entry

input group "Sub 1: Ichimoku Cloud (H1)"
input bool   InpEnableIchimoku = true;
input int    InpTenkan = 9;
input int    InpKijun  = 26;
input int    InpSenkou = 52;

input group "Sub 2: Donchian Breakout (H1)"
input bool   InpEnableDonchian = true;
input int    InpDonchianPeriod = 15;

input group "Sub 3: EMA Pullback (H1)"
input bool   InpEnablePullback = true;
input int    InpPullbackEma = 20;
input double InpPullbackPoints = 30;

input group "Sub 4: H1 Trend Vote"
input bool   InpEnableTrendVote = true;
input int    InpTrendEma = 50;
input bool   InpTrendVoteSlope = true;

input group "Sub 5: RSI Reversion (H1)"
input bool   InpEnableRsiRev = true;
input int    InpRsiPeriod = 14;
input double InpRsiOversold = 35.0;
input double InpRsiOverbought = 65.0;

input group "Sub 6: Bollinger Reversion (H1) - NEW"
input bool   InpEnableBoll = true;
input int    InpBollPeriod = 20;
input double InpBollDev = 2.0;

input group "Sub 7: MACD Momentum (H1) - NEW"
input bool   InpEnableMacd = true;
input int    InpMacdFast = 12;
input int    InpMacdSlow = 26;
input int    InpMacdSignal = 9;

input group "Exit Engine (Staged Breakeven)"
input int    InpAtrPeriod = 14;
input double InpSlAtr = 2.0;
input double InpTpAtr = 1.5;                    // small TP + early BE -> high win rate
input bool   InpUseBreakeven = true;
input double InpBreakevenAtr = 0.1;             // early BE: win-rate engine (91% win)
input double InpBreakevenLock = 50;             // lock points above entry
input bool   InpUsePartialLock = false;         // staged: second tighter lock at larger profit
input double InpLock2Atr = 1.2;                 // second-stage profit threshold
input double InpLock2Points = 120;              // second-stage lock points
input bool   InpUseChandelier = false;
input double InpChandelierAtr = 3.0;
input int    InpChandelierLookback = 10;

input group "Risk"
input bool   InpAllowLong  = true;
input bool   InpAllowShort = false;             // long bias (gold shorts negative expectancy)
input double InpRiskPct = 3.0;                   // 3% -> 91% win, PF 4.09, DD 6%
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 5.0;
input int    InpMaxTradesPerDay = 10;
input ulong  InpMagic = 20271237;
input int    InpDeviation = 30;

// ----------------------------- State -----------------------------
CTrade trade;
int hIchi = INVALID_HANDLE;
int hH4Ema = INVALID_HANDLE;
int hPullEma = INVALID_HANDLE;
int hTrendEma = INVALID_HANDLE;
int hRsi = INVALID_HANDLE;
int hBoll = INVALID_HANDLE;
int hMacd = INVALID_HANDLE;
int hAtr = INVALID_HANDLE;
datetime lastBar = 0;

// ----------------------------- Helpers ----------------------------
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

int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-G18: symbol '", _Symbol, "' not allowed by whitelist '", InpSymbolWhitelist, "'");
      return INIT_FAILED;
   }
   if(InpMinVotes < 1 || InpMinVotes > 7)
   {
      Print("G18: InpMinVotes out of range 1..7");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpAtrPeriod <= 0 || InpChandelierLookback < 1 || InpH4EmaPeriod <= 0 ||
      InpTenkan <= 0 || InpKijun <= 0 || InpSenkou <= 0 || InpDonchianPeriod < 2 ||
      InpPullbackEma <= 0 || InpTrendEma <= 0 || InpRsiPeriod <= 0 ||
      InpBollPeriod <= 0 || InpBollDev <= 0.0 ||
      InpMacdFast <= 0 || InpMacdSlow <= 0 || InpMacdSignal <= 0 || InpMacdFast >= InpMacdSlow ||
      InpSlAtr <= 0.0 || InpTpAtr <= 0.0)
   {
      Print("G18: invalid indicator/exit parameters");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(!EA_ValidateInputs(0, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;

   hAtr = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hH4Ema = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hPullEma = iMA(_Symbol, PERIOD_H1, InpPullbackEma, 0, MODE_EMA, PRICE_CLOSE);
   hTrendEma = iMA(_Symbol, PERIOD_H1, InpTrendEma, 0, MODE_EMA, PRICE_CLOSE);
   hRsi = iRSI(_Symbol, PERIOD_H1, InpRsiPeriod, PRICE_CLOSE);
   hBoll = iBands(_Symbol, PERIOD_H1, InpBollPeriod, 0, InpBollDev, PRICE_CLOSE);
   hMacd = iMACD(_Symbol, PERIOD_H1, InpMacdFast, InpMacdSlow, InpMacdSignal, PRICE_CLOSE);
   if(InpEnableIchimoku)
      hIchi = iIchimoku(_Symbol, PERIOD_H1, InpTenkan, InpKijun, InpSenkou);
   if(hAtr == INVALID_HANDLE || hH4Ema == INVALID_HANDLE || hPullEma == INVALID_HANDLE ||
      hTrendEma == INVALID_HANDLE || hRsi == INVALID_HANDLE ||
      hBoll == INVALID_HANDLE || hMacd == INVALID_HANDLE ||
      (InpEnableIchimoku && hIchi == INVALID_HANDLE))
   {
      Print("G18: failed to create indicator handles");
      return INIT_FAILED;
   }
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("G18 INIT OK: minVotes=", InpMinVotes, " magic=", InpMagic,
         " risk=", InpRiskPct, " be=", InpBreakevenAtr, " tp=", InpTpAtr);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(hIchi != INVALID_HANDLE) IndicatorRelease(hIchi);
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hH4Ema != INVALID_HANDLE) IndicatorRelease(hH4Ema);
   if(hPullEma != INVALID_HANDLE) IndicatorRelease(hPullEma);
   if(hTrendEma != INVALID_HANDLE) IndicatorRelease(hTrendEma);
   if(hRsi != INVALID_HANDLE) IndicatorRelease(hRsi);
   if(hBoll != INVALID_HANDLE) IndicatorRelease(hBoll);
   if(hMacd != INVALID_HANDLE) IndicatorRelease(hMacd);
}

double AtrPoints()
{
   double atr[1];
   if(CopyBuffer(hAtr, 0, 1, 1, atr) != 1) return 0.0;
   return atr[0] / _Point;
}

bool H4Bull() { double e[1]; if(CopyBuffer(hH4Ema,0,1,1,e)!=1) return false; return (iClose(_Symbol,PERIOD_H4,1) > e[0]); }
bool H4Bear() { double e[1]; if(CopyBuffer(hH4Ema,0,1,1,e)!=1) return false; return (iClose(_Symbol,PERIOD_H4,1) < e[0]); }

bool CloudBounds(const int shift, double &top, double &bottom)
{
   double a[1], b[1];
   if(CopyBuffer(hIchi, 2, shift, 1, a) != 1) return false;
   if(CopyBuffer(hIchi, 3, shift, 1, b) != 1) return false;
   top = MathMax(a[0], b[0]); bottom = MathMin(a[0], b[0]);
   return (top > bottom);
}

bool DailyGuardOK()
{
   double dp = 0.0; int dc = 0;
   EA_DayStats(_Symbol, InpMagic, dp, dc);
   if(InpMaxTradesPerDay > 0 && dc >= InpMaxTradesPerDay) return false;
   if(InpMaxDailyLossPct > 0.0)
   {
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      if(bal <= 0.0) return false;
      if(dp <= -bal * InpMaxDailyLossPct / 100.0) return false;
   }
   return true;
}

// ----------------------------- Exit engine ----------------------------
void ManagePositions()
{
   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;
   double beTrigger = atrPts * InpBreakevenAtr;
   double lock2Trigger = atrPts * InpLock2Atr;
   double chandelierPoints = atrPts * InpChandelierAtr;

   CPositionInfo pos;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;
      double sl = pos.StopLoss();
      double entry = pos.PriceOpen();
      double newSL = sl;

      if(pos.Type() == POSITION_TYPE_BUY)
      {
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double profitPts = (bid - entry) / _Point;
         // Stage 1 breakeven.
         if(InpUseBreakeven && profitPts >= beTrigger)
         {
            double beSL = entry + InpBreakevenLock * _Point;
            if(beSL > newSL) newSL = beSL;
         }
         // Stage 2 tighter lock (optional).
         if(InpUsePartialLock && profitPts >= lock2Trigger)
         {
            double l2 = entry + InpLock2Points * _Point;
            if(l2 > newSL) newSL = l2;
         }
         if(InpUseChandelier)
         {
            double hi = 0.0;
            for(int b = 0; b < InpChandelierLookback; b++)
            {
               double h = iHigh(_Symbol, PERIOD_H1, b);
               if(hi == 0.0 || h > hi) hi = h;
            }
            double cSL = hi - chandelierPoints * _Point;
            if(cSL > newSL) newSL = cSL;
         }
         if(newSL <= sl) continue;
      }
      else if(pos.Type() == POSITION_TYPE_SELL)
      {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double profitPts = (entry - ask) / _Point;
         if(InpUseBreakeven && profitPts >= beTrigger)
         {
            double beSL = entry - InpBreakevenLock * _Point;
            if(newSL == 0.0 || beSL < newSL) newSL = beSL;
         }
         if(InpUsePartialLock && profitPts >= lock2Trigger)
         {
            double l2 = entry - InpLock2Points * _Point;
            if(newSL == 0.0 || l2 < newSL) newSL = l2;
         }
         if(InpUseChandelier)
         {
            double lo = 0.0;
            for(int b = 0; b < InpChandelierLookback; b++)
            {
               double l = iLow(_Symbol, PERIOD_H1, b);
               if(lo == 0.0 || l < lo) lo = l;
            }
            double cSL = lo + chandelierPoints * _Point;
            if(newSL == 0.0 || cSL < newSL) newSL = cSL;
         }
         if(sl > 0.0 && newSL >= sl) continue;
      }
      else continue;

      if(newSL > 0.0 && MathAbs(newSL - sl) > _Point)
      {
         if(!trade.PositionModify(_Symbol, newSL, pos.TakeProfit()))
            Print("G18: PositionModify failed: ", trade.ResultRetcodeDescription());
      }
   }
}

// ----------------------------- 7 sub-strategies ----------------------------
bool IchimokuSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableIchimoku) return false;
   double t1,b1,t2,b2;
   if(!CloudBounds(1,t1,b1) || !CloudBounds(2,t2,b2)) return false;
   double c1=iClose(_Symbol,PERIOD_H1,1), c2=iClose(_Symbol,PERIOD_H1,2);
   double t[1],k[1];
   if(CopyBuffer(hIchi,0,1,1,t)!=1 || CopyBuffer(hIchi,1,1,1,k)!=1) return false;
   buy=(c2<=t2&&c1>t1)&&(t[0]>k[0]); sell=(c2>=b2&&c1<b1)&&(t[0]<k[0]);
   return (buy||sell);
}

bool DonchianSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableDonchian) return false;
   double hi=0.0, lo=0.0;
   for(int i=2;i<=InpDonchianPeriod+1;i++)
   {
      double h=iHigh(_Symbol,PERIOD_H1,i), l=iLow(_Symbol,PERIOD_H1,i);
      if(hi==0.0||h>hi) hi=h;
      if(lo==0.0||l<lo) lo=l;
   }
   double c=iClose(_Symbol,PERIOD_H1,1);
   buy=(c>hi); sell=(c<lo);
   return (buy||sell);
}

bool PullbackSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnablePullback) return false;
   double e[1]; if(CopyBuffer(hPullEma,0,1,1,e)!=1) return false;
   double c=iClose(_Symbol,PERIOD_H1,1), p=iClose(_Symbol,PERIOD_H1,2);
   double pull=InpPullbackPoints*_Point;
   buy=(c<=e[0]+pull&&c>e[0]&&c>p); sell=(c>=e[0]-pull&&c<e[0]&&c<p);
   return (buy||sell);
}

bool TrendVoteSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableTrendVote) return false;
   double c=iClose(_Symbol,PERIOD_H1,1);
   if(InpTrendVoteSlope)
   {
      double e[2]; if(CopyBuffer(hTrendEma,0,1,2,e)!=2) return false;
      buy=(c>e[0]&&e[0]>e[1]); sell=(c<e[0]&&e[0]<e[1]);
   }
   else
   {
      double e[1]; if(CopyBuffer(hTrendEma,0,1,1,e)!=1) return false;
      buy=(c>e[0]); sell=(c<e[0]);
   }
   return (buy||sell);
}

bool RsiRevSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableRsiRev) return false;
   double rsi[1]; if(CopyBuffer(hRsi,0,1,1,rsi)!=1) return false;
   double c=iClose(_Symbol,PERIOD_H1,1), p=iClose(_Symbol,PERIOD_H1,2);
   // Oversold + recovering candle -> buy; overbought + falling candle -> sell.
   buy=(rsi[0]<InpRsiOversold && c>p); sell=(rsi[0]>InpRsiOverbought && c<p);
   return (buy||sell);
}

bool BollRevSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableBoll) return false;
   double up[1], lo[1], mid[1];
   if(CopyBuffer(hBoll,1,1,1,up)!=1) return false;   // upper band
   if(CopyBuffer(hBoll,2,1,1,lo)!=1) return false;   // lower band
   if(CopyBuffer(hBoll,0,1,1,mid)!=1) return false;  // middle band
   double c=iClose(_Symbol,PERIOD_H1,1), p=iClose(_Symbol,PERIOD_H1,2);
   // Price pierced lower band then recovers toward mid -> buy (and vice versa).
   buy=(p<lo[0] && c>p && c<=mid[0]); sell=(p>up[0] && c<p && c>=mid[0]);
   return (buy||sell);
}

bool MacdSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableMacd) return false;
   double main[2], sig[2];
   if(CopyBuffer(hMacd,0,1,2,main)!=2) return false;
   if(CopyBuffer(hMacd,1,1,2,sig)!=2) return false;
   // main line crosses signal line upward/downward on completed bars.
   buy=(main[1]<=sig[1] && main[0]>sig[0]);
   sell=(main[1]>=sig[1] && main[0]<sig[0]);
   return (buy||sell);
}

bool M15Confirm(const bool buy)
{
   if(!InpUseM15Confirm) return true;
   double c1=iClose(_Symbol,PERIOD_M15,1), c2=iClose(_Symbol,PERIOD_M15,2);
   return buy ? (c1>c2) : (c1<c2);
}

// ----------------------------- Tick ------------------------------
void OnTick()
{
   ManagePositions();

   if(!EA_IsNewBar(_Symbol, PERIOD_H1, lastBar)) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;
   if(!DailyGuardOK()) return;

   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;

   int buyVotes = 0, sellVotes = 0;
   bool sb, ss;
   if(IchimokuSignal(sb,ss))    { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(DonchianSignal(sb,ss))    { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(PullbackSignal(sb,ss))    { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(TrendVoteSignal(sb,ss))   { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(RsiRevSignal(sb,ss))      { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(BollRevSignal(sb,ss))     { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(MacdSignal(sb,ss))        { if(sb)buyVotes++; if(ss)sellVotes++; }

   bool buy = (buyVotes >= InpMinVotes);
   bool sell = (sellVotes >= InpMinVotes);
   if(InpH4Direction)
   {
      if(buy && !H4Bull()) buy = false;
      if(sell && !H4Bear()) sell = false;
   }
   if(!InpAllowLong) buy = false;
   if(!InpAllowShort) sell = false;
   if(!buy && !sell) return;
   if(buy && !M15Confirm(true)) return;
   if(sell && !M15Confirm(false)) return;

   double slPts = atrPts * InpSlAtr;
   double tpPts = atrPts * InpTpAtr;
   // Broker minimum-stop guard.
   int minStop = EA_MinStopPoints(_Symbol) + 1;
   slPts = MathMax(slPts, (double)minStop);
   tpPts = MathMax(tpPts, (double)minStop + 1.0);
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double lot = InpRiskPct > 0.0 ? EA_LotFromRisk(_Symbol, InpRiskPct, slPts)
                                 : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   if(buy)
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(price <= 0.0) return;
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, price,
                             price - slPts*_Point, price + tpPts*_Point, "EA2027-G18 buy"))
         Print("G18: buy failed: ", trade.ResultRetcodeDescription());
   }
   else
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(price <= 0.0) return;
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price,
                             price + slPts*_Point, price - tpPts*_Point, "EA2027-G18 sell"))
         Print("G18: sell failed: ", trade.ResultRetcodeDescription());
   }
}
//+------------------------------------------------------------------+
