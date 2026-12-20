//+------------------------------------------------------------------+
//| EA2027-G19 GoldNovadeckStrategy                                   |
//| Serial: EA2027-G19 | Version: 1.00                               |
//| 9 sub-strategies voted confluence + "Ratchet Runner" exit engine.  |
//| Fresh design: ADX/DI, Stochastic, CCI, SAR, Williams %R,          |
//| EMA golden-cross, ROC, DeMarker, Momentum Thrust (all new).        |
//| Exit: early breakeven locks wins; chandelier trailing rides        |
//| trend runners -> targets BOTH high win rate and high return.       |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

// ----------------------------- Inputs -----------------------------
input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Multi-Timeframe & Vote"
input int    InpMinVotes = 2;                   // min agreeing voters (1..9)
input bool   InpH4Direction = true;             // H4 EMA200 sets allowed direction
input int    InpH4EmaPeriod = 200;
input bool   InpUseM15Confirm = true;           // M15 confirmation bar before entry

input group "Sub 1: ADX/DI Trend (H1) - NEW"
input bool   InpEnableAdx = true;
input int    InpAdxPeriod = 14;
input double InpAdxMinLevel = 20.0;

input group "Sub 2: Stochastic Cross (H1) - NEW"
input bool   InpEnableStoch = true;
input int    InpStochK = 14;
input int    InpStochD = 3;
input int    InpStochSlow = 3;
input double InpStochOversold = 25.0;
input double InpStochOverbought = 75.0;

input group "Sub 3: CCI Reversion (H1) - NEW"
input bool   InpEnableCci = true;
input int    InpCciPeriod = 14;
input double InpCciLevel = 100.0;

input group "Sub 4: Parabolic SAR Flip (H1) - NEW"
input bool   InpEnableSar = true;
input double InpSarStep = 0.02;
input double InpSarMaximum = 0.2;

input group "Sub 5: Williams %R Reversion (H1) - NEW"
input bool   InpEnableWpr = true;
input int    InpWprPeriod = 14;
input double InpWprOversold = -80.0;            // buy zone <= -80
input double InpWprOverbought = -20.0;          // sell zone >= -20

input group "Sub 6: EMA Golden Cross (H1) - NEW"
input bool   InpEnableEmaCross = true;
input int    InpFastEma = 20;
input int    InpSlowEma = 50;

input group "Sub 7: ROC Momentum (H1) - NEW"
input bool   InpEnableRoc = true;
input int    InpRocPeriod = 12;

input group "Sub 8: DeMarker Reversion (H1) - NEW"
input bool   InpEnableDeM = true;
input int    InpDeMPeriod = 14;
input double InpDeMOversold = 0.3;
input double InpDeMOverbought = 0.7;

input group "Sub 9: Momentum Thrust (H1) - NEW"
input bool   InpEnableMomentum = true;
input int    InpMomentumPeriod = 10;
input double InpMomentumLevel = 100.0;

input group "Exit Engine (Ratchet Runner)"
input int    InpAtrPeriod = 14;
input double InpSlAtr = 2.0;                    // initial stop distance
input double InpTpAtr = 6.0;                    // wide cap; chandelier usually exits first
input bool   InpUseBreakeven = false;           // OFF in final tuned config: early BE caps runners
input double InpBreakevenAtr = 0.15;            // early trigger -> high win rate (unused when BE off)
input double InpBreakevenLock = 40;             // lock points above entry (unused when BE off)
input bool   InpUsePartialLock = false;         // OFF: let winners run to chandelier
input double InpLock2Atr = 1.0;                 // chandelier activation threshold (best=1.0)
input double InpLock2Points = 120;
input bool   InpUseChandelier = true;           // stage 3: ride trend runners (return engine)
input double InpChandelierAtr = 1.5;            // best balanced on node exhaustive grid
input int    InpChandelierLookback = 8;

input group "Risk"
input bool   InpAllowLong  = true;
input bool   InpAllowShort = false;             // long bias (gold shorts negative expectancy)
input double InpRiskPct = 2.0;
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 5.0;
input int    InpMaxTradesPerDay = 10;
input ulong  InpMagic = 20271238;
input int    InpDeviation = 30;

// ----------------------------- State -----------------------------
CTrade trade;
int hAdx = INVALID_HANDLE;
int hStoch = INVALID_HANDLE;
int hCci = INVALID_HANDLE;
int hSar = INVALID_HANDLE;
int hWpr = INVALID_HANDLE;
int hFastEma = INVALID_HANDLE;
int hSlowEma = INVALID_HANDLE;
int hDeM = INVALID_HANDLE;
int hMomentum = INVALID_HANDLE;
int hH4Ema = INVALID_HANDLE;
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
      Print("EA2027-G19: symbol '", _Symbol, "' not allowed by whitelist '", InpSymbolWhitelist, "'");
      return INIT_FAILED;
   }
   if(InpMinVotes < 1 || InpMinVotes > 9)
   {
      Print("G19: InpMinVotes out of range 1..9");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpAdxPeriod <= 0 || InpStochK <= 0 || InpStochD <= 0 || InpStochSlow <= 0 ||
      InpCciPeriod <= 0 || InpSarStep <= 0.0 || InpSarMaximum <= InpSarStep ||
      InpWprPeriod <= 0 || InpFastEma <= 0 || InpSlowEma <= 0 || InpFastEma >= InpSlowEma ||
      InpRocPeriod <= 1 || InpDeMPeriod <= 0 || InpMomentumPeriod <= 0 ||
      InpAtrPeriod <= 0 || InpChandelierLookback < 1 || InpH4EmaPeriod <= 0 ||
      InpSlAtr <= 0.0 || InpTpAtr <= 0.0)
   {
      Print("G19: invalid indicator/exit parameters");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(!EA_ValidateInputs(0, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;

   hAtr      = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hH4Ema    = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hAdx      = iADX(_Symbol, PERIOD_H1, InpAdxPeriod);
   hStoch    = iStochastic(_Symbol, PERIOD_H1, InpStochK, InpStochD, InpStochSlow, MODE_SMA, STO_LOWHIGH);
   hCci      = iCCI(_Symbol, PERIOD_H1, InpCciPeriod, PRICE_TYPICAL);
   hSar      = iSAR(_Symbol, PERIOD_H1, InpSarStep, InpSarMaximum);
   hWpr      = iWPR(_Symbol, PERIOD_H1, InpWprPeriod);
   hFastEma  = iMA(_Symbol, PERIOD_H1, InpFastEma, 0, MODE_EMA, PRICE_CLOSE);
   hSlowEma  = iMA(_Symbol, PERIOD_H1, InpSlowEma, 0, MODE_EMA, PRICE_CLOSE);
   hDeM      = iDeMarker(_Symbol, PERIOD_H1, InpDeMPeriod);
   hMomentum = iMomentum(_Symbol, PERIOD_H1, InpMomentumPeriod, PRICE_CLOSE);

   if(hAtr == INVALID_HANDLE || hH4Ema == INVALID_HANDLE || hAdx == INVALID_HANDLE ||
      hStoch == INVALID_HANDLE || hCci == INVALID_HANDLE || hSar == INVALID_HANDLE ||
      hWpr == INVALID_HANDLE || hFastEma == INVALID_HANDLE || hSlowEma == INVALID_HANDLE ||
      hDeM == INVALID_HANDLE || hMomentum == INVALID_HANDLE)
   {
      Print("G19: failed to create indicator handles");
      return INIT_FAILED;
   }
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("G19 INIT OK: minVotes=", InpMinVotes, " magic=", InpMagic,
         " risk=", InpRiskPct, " be=", InpBreakevenAtr, " sl=", InpSlAtr, " tp=", InpTpAtr);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   int handles[] = { hAdx, hStoch, hCci, hSar, hWpr, hFastEma, hSlowEma,
                     hDeM, hMomentum, hH4Ema, hAtr };
   for(int i = 0; i < ArraySize(handles); i++)
      if(handles[i] != INVALID_HANDLE) IndicatorRelease(handles[i]);
}

double AtrPoints()
{
   double atr[1];
   if(CopyBuffer(hAtr, 0, 1, 1, atr) != 1) return 0.0;
   return atr[0] / _Point;
}

bool H4Bull() { double e[1]; if(CopyBuffer(hH4Ema,0,1,1,e)!=1) return false; return (iClose(_Symbol,PERIOD_H4,1) > e[0]); }
bool H4Bear() { double e[1]; if(CopyBuffer(hH4Ema,0,1,1,e)!=1) return false; return (iClose(_Symbol,PERIOD_H4,1) < e[0]); }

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

// ----------------------------- Ratchet Runner exit engine ----------------------------
void ManagePositions()
{
   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;
   double beTrigger  = atrPts * InpBreakevenAtr;
   double lock2Trigger = atrPts * InpLock2Atr;
   double chandelierPoints = atrPts * InpChandelierAtr;

   CPositionInfo pos;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;
      double sl = pos.StopLoss();
      double tp = pos.TakeProfit();
      double entry = pos.PriceOpen();
      double newSL = sl;
      double newTP = tp;

      if(pos.Type() == POSITION_TYPE_BUY)
      {
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double profitPts = (bid - entry) / _Point;

         // Stage 1: early breakeven -> lock a small win on most trades.
         if(InpUseBreakeven && profitPts >= beTrigger)
         {
            double beSL = entry + InpBreakevenLock * _Point;
            if(beSL > newSL) newSL = beSL;
         }
         // Stage 2: tighter lock at larger profit.
         if(InpUsePartialLock && profitPts >= lock2Trigger)
         {
            double l2 = entry + InpLock2Points * _Point;
            if(l2 > newSL) newSL = l2;
         }
         // Stage 3: chandelier trailing -> ride trend runners for high return.
         if(InpUseChandelier && profitPts >= lock2Trigger)
         {
            double hi = 0.0;
            for(int b = 1; b <= InpChandelierLookback; b++)
            {
               double h = iHigh(_Symbol, PERIOD_H1, b);
               if(hi == 0.0 || h > hi) hi = h;
            }
            double cSL = hi - chandelierPoints * _Point;
            if(cSL > newSL) newSL = cSL;
            // Widen TP so the runner is not capped early; chandelier is the real exit.
            double wideTP = entry + InpTpAtr * atrPts * _Point;
            if(newTP == 0.0 || wideTP > newTP) newTP = wideTP;
         }
         if(newSL <= sl && MathAbs(newTP - tp) <= _Point) continue;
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
         if(InpUseChandelier && profitPts >= lock2Trigger)
         {
            double lo = 0.0;
            for(int b = 1; b <= InpChandelierLookback; b++)
            {
               double l = iLow(_Symbol, PERIOD_H1, b);
               if(lo == 0.0 || l < lo) lo = l;
            }
            double cSL = lo + chandelierPoints * _Point;
            if(newSL == 0.0 || cSL < newSL) newSL = cSL;
            double wideTP = entry - InpTpAtr * atrPts * _Point;
            if(newTP == 0.0 || wideTP < newTP) newTP = wideTP;
         }
         if(sl > 0.0 && newSL >= sl && MathAbs(newTP - tp) <= _Point) continue;
      }
      else continue;

      if(MathAbs(newSL - sl) > _Point || MathAbs(newTP - tp) > _Point)
      {
         if(!trade.PositionModify(_Symbol, newSL, newTP))
            Print("G19: PositionModify failed: ", trade.ResultRetcodeDescription());
      }
   }
}

// ----------------------------- 9 sub-strategies ----------------------------
// Each returns true if it produced a directional vote; buy/sell flags set accordingly.

bool AdxSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableAdx) return false;
   // Event-based: +DI/-DI cross with ADX confirming a trend is present.
   double adx[1], pd[2], md[2];
   if(CopyBuffer(hAdx,0,1,1,adx)!=1 || CopyBuffer(hAdx,1,1,2,pd)!=2 || CopyBuffer(hAdx,2,1,2,md)!=2) return false;
   if(adx[0] < InpAdxMinLevel) return false;
   buy=(pd[1]<=md[1] && pd[0]>md[0]);   // +DI crosses above -DI
   sell=(pd[1]>=md[1] && pd[0]<md[0]);  // -DI crosses above +DI
   return (buy||sell);
}

bool StochSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableStoch) return false;
   double k[2], d[2];
   if(CopyBuffer(hStoch,0,1,2,k)!=2 || CopyBuffer(hStoch,1,1,2,d)!=2) return false;
   // k[0]=bar1, k[1]=bar2. Bullish cross from oversold zone.
   buy=(k[1]<=d[1] && k[0]>d[0] && k[0]<InpStochOversold);
   sell=(k[1]>=d[1] && k[0]<d[0] && k[0]>InpStochOverbought);
   return (buy||sell);
}

bool CciSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableCci) return false;
   double c[2];
   if(CopyBuffer(hCci,0,1,2,c)!=2) return false;
   // Turning up out of oversold -> buy; turning down out of overbought -> sell.
   buy=(c[1]<-InpCciLevel && c[0]>c[1]);
   sell=(c[1]>InpCciLevel && c[0]<c[1]);
   return (buy||sell);
}

bool SarSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableSar) return false;
   // Event-based: SAR flips from above price to below (or vice versa) on closed bars.
   double s[2];
   if(CopyBuffer(hSar,0,1,2,s)!=2) return false;
   double c1=iClose(_Symbol,PERIOD_H1,1), c2=iClose(_Symbol,PERIOD_H1,2);
   buy=(c2<s[1] && c1>s[0]);    // flipped bullish
   sell=(c2>s[1] && c1<s[0]);   // flipped bearish
   return (buy||sell);
}

bool WprSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableWpr) return false;
   double w[2];
   if(CopyBuffer(hWpr,0,1,2,w)!=2) return false;
   // %R in [-100,0]; turning up from deep oversold -> buy.
   buy=(w[1]<=InpWprOversold && w[0]>w[1]);
   sell=(w[1]>=InpWprOverbought && w[0]<w[1]);
   return (buy||sell);
}

bool EmaCrossSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableEmaCross) return false;
   double f[2], s[2];
   if(CopyBuffer(hFastEma,0,1,2,f)!=2 || CopyBuffer(hSlowEma,0,1,2,s)!=2) return false;
   buy=(f[1]<=s[1] && f[0]>s[0]);   // golden cross
   sell=(f[1]>=s[1] && f[0]<s[0]);  // death cross
   return (buy||sell);
}

bool RocSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableRoc) return false;
   // Rate of change computed from close prices (no built-in iROC in MQL5).
   double c1=iClose(_Symbol,PERIOD_H1,1), p1=iClose(_Symbol,PERIOD_H1,1+InpRocPeriod);
   double c2=iClose(_Symbol,PERIOD_H1,2), p2=iClose(_Symbol,PERIOD_H1,2+InpRocPeriod);
   if(p1<=0.0 || p2<=0.0) return false;
   double r1=(c1-p1)/p1;  // ROC at bar 1
   double r2=(c2-p2)/p2;  // ROC at bar 2
   buy=(r2<=0.0 && r1>0.0);     // momentum flips positive
   sell=(r2>=0.0 && r1<0.0);
   return (buy||sell);
}

bool DeMSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableDeM) return false;
   double dm[2];
   if(CopyBuffer(hDeM,0,1,2,dm)!=2) return false;
   buy=(dm[1]<InpDeMOversold && dm[0]>dm[1]);
   sell=(dm[1]>InpDeMOverbought && dm[0]<dm[1]);
   return (buy||sell);
}

bool MomentumSignal(bool &buy, bool &sell)
{
   buy=false; sell=false;
   if(!InpEnableMomentum) return false;
   double m[2];
   if(CopyBuffer(hMomentum,0,1,2,m)!=2) return false;
   buy=(m[1]<=InpMomentumLevel && m[0]>InpMomentumLevel && m[0]>m[1]);
   sell=(m[1]>=InpMomentumLevel && m[0]<InpMomentumLevel && m[0]<m[1]);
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
   if(AdxSignal(sb,ss))       { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(StochSignal(sb,ss))     { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(CciSignal(sb,ss))       { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(SarSignal(sb,ss))       { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(WprSignal(sb,ss))       { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(EmaCrossSignal(sb,ss))  { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(RocSignal(sb,ss))       { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(DeMSignal(sb,ss))       { if(sb)buyVotes++; if(ss)sellVotes++; }
   if(MomentumSignal(sb,ss))  { if(sb)buyVotes++; if(ss)sellVotes++; }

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
                             price - slPts*_Point, price + tpPts*_Point, "EA2027-G19 buy"))
         Print("G19: buy failed: ", trade.ResultRetcodeDescription());
   }
   else
   {
      double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(price <= 0.0) return;
      if(!trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, price,
                             price + slPts*_Point, price - tpPts*_Point, "EA2027-G19 sell"))
         Print("G19: sell failed: ", trade.ResultRetcodeDescription());
   }
}
//+------------------------------------------------------------------+
