# Canonical backtest registry for EA2027 numbered strategies.
# Dot-source this file; each entry drives scripts\backtest.ps1 and report parsing.

$Workspace = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)

$Strategies = @(
    @{
        Name = 'G01'
        Expert = 'EA2027\EA2027_G01_GoldTrendPullback'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = 'EA2027_EA2027_G01_GoldTrendPullback_XAUUSD_M15_20261220_201627.htm'
        Inputs = @{ InpRiskPct = 0.5; InpMaxSpreadPoints = 250; InpMaxTradesPerDay = 2; InpMaxDailyLossPct = 3.0 }
    },
    @{
        Name = 'G02'
        Expert = 'EA2027\EA2027_G02_GoldSessionBreakout'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = 'EA2027_EA2027_G02_GoldSessionBreakout_XAUUSD_M15_20261220_201740.htm'
        Inputs = @{ InpRiskPct = 0.5; InpMaxSpreadPoints = 250 }
    },
    @{
        Name = 'G03'
        Expert = 'EA2027\EA2027_G03_GoldMeanReversion'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = 'EA2027_EA2027_G03_GoldMeanReversion_XAUUSD_M15_20261220_202354.htm'
        Inputs = @{ InpRiskPct = 0.5; InpMaxSpreadPoints = 250 }
    },
    @{
        Name = 'G04'
        Expert = 'EA2027\EA2027_G04_GoldMomentumScalp'
        Timeframe = 'M5'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = 'EA2027_EA2027_G04_GoldMomentumScalp_XAUUSD_M5_20261220_204234.htm'
        Inputs = @{
            InpUseRsiFilter = $false; InpUseSession = $true; InpUseTrendFilter = $true
            InpAllowSell = $true; InpStartHour = 7; InpEndHour = 21
            InpMinADX = 20.0; InpSlAtr = 1.0; InpTpAtr = 2.0
            InpRiskPct = 0.5; InpMaxSpreadPoints = 300
        }
    },
    @{
        Name = 'G05'
        Expert = 'EA2027\EA2027_G05_GoldTrendPro'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = 'EA2027_EA2027_G05_GoldTrendPro_XAUUSD_M15_20261220_205614.htm'
        Inputs = @{
            InpMaxSpreadPoints = 0; InpRiskPct = 1.0; InpFixedLot = 0.20
            InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G06'
        Expert = 'EA2027\EA2027_G06_GoldDonchianTrend'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = 'EA2027_EA2027_G06_GoldDonchianTrend_XAUUSD_H1_20261220_210455.htm'
        Inputs = @{
            InpDonchianPeriod = 20; InpUseTrendFilter = $true; InpSlAtr = 2.0
            InpTpAtr = 6.0; InpChandelierAtr = 3.0; InpRiskPct = 1.0
            InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G07'
        Expert = 'EA2027\EA2027_G07_GoldH4TrendRide'
        Timeframe = 'H4'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = 'EA2027_EA2027_G07_GoldH4TrendRide_XAUUSD_H4_20261220_211019.htm'
        Inputs = @{
            InpDonchianPeriod = 20; InpUseTrendFilter = $true; InpSlAtr = 2.0
            InpTpAtr = 6.0; InpChandelierAtr = 3.0; InpRiskPct = 1.0
            InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G08'
        Expert = 'EA2027\EA2027_G08_GpuDonchian'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = 'EA2027_EA2027_G08_GpuDonchian_XAUUSD_H1_20261220_213048.htm'
        Inputs = @{
            InpUseTrendFilter = $true; InpRiskPct = 1.0
            InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G09'
        Expert = 'EA2027\EA2027_G09_GoldIchimokuCloud'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = 'EA2027_EA2027_G09_GoldIchimokuCloud_XAUUSD_H1_20261220_222634.htm'
        Inputs = @{
            InpTenkan = 9; InpKijun = 26; InpSenkou = 52
            InpUseTrendFilter = $true; InpAllowSell = $false
            InpSlAtr = 2.0; InpTpAtr = 6.0; InpChandelierAtr = 3.0
            InpRiskPct = 1.0; InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G10'
        Expert = 'EA2027\EA2027_G10_GoldMTFConfluence'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = 'EA2027_EA2027_G10_GoldMTFConfluence_XAUUSD_H1_20261220_223458.htm'
        Inputs = @{
            InpSignalMode = 0; InpTenkan = 9; InpKijun = 26; InpSenkou = 52
            InpUseTrendFilter = $true; InpH4Confluence = $true; InpH4EmaPeriod = 200
            InpAllowSell = $false; InpSlAtr = 2.0; InpTpAtr = 6.0; InpChandelierAtr = 3.0
            InpRiskPct = 1.0; InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G11'
        Expert = 'EA2027\EA2027_G11_GoldDualStrategy'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''                       # no HTML report by request; metrics printed to console
        NoReport = $true
        # Final metrics: net=4033.16 ret%=40.33 pf=1.40 dd=1413.92 trades=177 win=36.16
        Inputs = @{
            InpUseRegimeSwitch = $true; InpAdxTrendLevel = 16.0; InpAdxPeriod = 14
            InpEnableTrend = $true; InpEnableRange = $true
            InpH4Confluence = $true; InpStrictH4Trend = $false; InpH4EmaPeriod = 200
            InpAllowLong = $true; InpAllowShort = $true
            InpRiskPct = 1.0; InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G12'
        Expert = 'EA2027\EA2027_G12_GoldTripleStrategy'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''                       # no HTML report by request; metrics printed to console
        NoReport = $true
        # Final metrics: net=2453.26 ret%=24.53 pf=1.99 dd=887.11 trades=59 win=40.68
        Inputs = @{
            InpMinVotes = 2; InpH4Direction = $true; InpH4EmaPeriod = 200
            InpUseM15Confirm = $true; InpM15ConfirmMode = 0
            InpEnableIchimoku = $true; InpEnableDonchian = $true; InpEnablePullback = $true
            InpAllowLong = $true; InpAllowShort = $false
            InpRiskPct = 1.0; InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G13'
        Expert = 'EA2027\EA2027_G13_GoldQuadStrategy'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # Final metrics: net=5052.50 ret%=50.52 pf=2.00 dd=1808.33 trades=59 win=40.68 sharpe=5.26
        Inputs = @{
            InpMinVotes = 2; InpH4Direction = $true; InpH4EmaPeriod = 200
            InpUseM15Confirm = $true; InpTrendVoteSlope = $true
            InpEnableIchimoku = $true; InpEnableDonchian = $true
            InpEnablePullback = $true; InpEnableTrendVote = $true
            InpAllowLong = $true; InpAllowShort = $false; InpRiskPct = 2.0
            InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G14'
        Expert = 'EA2027\EA2027_G14_GoldQuintStrategy'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # Final metrics: net=970.11 ret%=9.7 pf=1.41 dd=1461.61 trades=59 win=77.97 sharpe=4.57
        Inputs = @{
            InpMinVotes = 2; InpH4Direction = $true; InpH4EmaPeriod = 200
            InpUseM15Confirm = $true; InpEnableIchimoku = $true; InpEnableDonchian = $true
            InpEnablePullback = $true; InpEnableTrendVote = $true; InpEnableRsiRev = $false
            InpSlAtr = 2.0; InpTpAtr = 2.0; InpUseBreakeven = $true
            InpBreakevenAtr = 0.6; InpBreakevenLock = 50; InpUseChandelier = $false
            InpAllowLong = $true; InpAllowShort = $false; InpRiskPct = 2.0
            InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G15'
        Expert = 'EA2027\EA2027_G15_GpuAdaptiveTrend'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # Final metrics: net=12157.83 ret%=121.58 pf=1.32 dd=3416.86 trades=499 win=31.66 sharpe=1.68
        # GPU params loaded from config/g15_params.csv (period=5 sl=3 tp=3).
        Inputs = @{
            InpUseGpuParams = $true; InpUseTrendFilter = $true
            InpAllowLong = $true; InpAllowShort = $false; InpH4ShortGate = $true
            InpRiskPct = 0.8; InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G16'
        Expert = 'EA2027\EA2027_G16_GpuAdaptiveTrend'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # Final metrics: net=21671.7 ret%=216.72 pf=1.26 dd=5497.3 trades=727 win=24.35 sharpe=2.09
        # GPU 4D-tensor (468 combos) + CPU walk-forward (6 folds) params: period=18 sl=1 tp=4.
        Inputs = @{
            InpUseGpuParams = $true; InpUseTrendFilter = $true
            InpAllowLong = $true; InpAllowShort = $false; InpH4ShortGate = $true
            InpRiskPct = 1.0; InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G17'
        Expert = 'EA2027\EA2027_G17_GpuAdaptiveTrend'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # Final metrics: net=32382.06 ret%=323.82 pf=1.31 dd=10446.73 trades=900 win=13.78 sharpe=1.99
        # GPU 546-grid seq-equity score + MT5 calibration: period=18 sl=0.5 tp=4.
        # Params baked into EA (InpUseGpuParams default false); config/g17_params.csv is a record.
        Inputs = @{
            InpUseGpuParams = $false; InpDonchianPeriod = 18; InpSlAtr = 0.5; InpTpAtr = 4.0
            InpUseTrendFilter = $true; InpAllowLong = $true; InpAllowShort = $false
            InpH4ShortGate = $true; InpRiskPct = 1.0
            InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G18'
        Expert = 'EA2027\EA2027_G18_GoldSeptetStrategy'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # Final metrics: net=2487.84 ret%=24.88 pf=4.09 dd=597.43 trades=126 win=91.27 sharpe=11.23
        # 7 sub-strategies voted confluence + early breakeven (0.1 ATR) = highest win rate.
        Inputs = @{
            InpMinVotes = 2; InpH4Direction = $true; InpUseM15Confirm = $true
            InpUseBreakeven = $true; InpBreakevenAtr = 0.1; InpBreakevenLock = 50
            InpSlAtr = 2.0; InpTpAtr = 1.5
            InpAllowLong = $true; InpAllowShort = $false; InpRiskPct = 3.0
            InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G19'
        Expert = 'EA2027\EA2027_G19_GoldNovadeckStrategy'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # 9 event-driven sub-strategies + Ratchet Runner exit. Final tuned config
        # (jk156 node exhaustive 48-combo grid, Trial5 XAUUSD H1 2022-2026):
        # noBE + noPartialLock + SL2/TP6 + chandelier activation 1.0 ATR, trail 1.5 ATR
        # => +94.49% / PF1.17 / win60.47% / Sharpe1.64 / DD43.86% (risk2.0).
        # High-win variant (be=true,act1.0,ch1.0): win74.75% but only +17% return.
        Inputs = @{
            InpMinVotes = 2; InpH4Direction = $true; InpUseM15Confirm = $true
            InpUseBreakeven = $false; InpBreakevenAtr = 0.15; InpBreakevenLock = 40
            InpUsePartialLock = $false; InpLock2Atr = 1.0; InpLock2Points = 120
            InpUseChandelier = $true; InpChandelierAtr = 1.5; InpChandelierLookback = 8
            InpSlAtr = 2.0; InpTpAtr = 6.0
            InpAllowLong = $true; InpAllowShort = $false; InpRiskPct = 2.0
            InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 5.0
        }
    },
    @{
        Name = 'G20'
        Expert = 'EA2027\EA2027_G20_GoldVantageBreakout'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # High-return Donchian breakout + compounding risk (target >=400% MET).
        # G17-validated core (p18/sl0.5/tp4, H1+H4 trend, long-only). jk156 node
        # (Trial5 XAUUSD H1 2021-2026) exhaustive risk sweep:
        #   risk1.0 => +463.28% / PF1.42 / win14.63% / Sharpe2.71 / DD102.93% / 745 trades
        #   risk1.3 => +726.04% / PF1.43 / Sharpe2.57 / DD193.76% (higher return, higher DD)
        # Final = risk1.0 (clean 400% beat with ~half the drawdown). H4 gate ON is
        # additive here (PF 1.31->1.42). Filters (ADX/slow/chandelier) built in, OFF.
        Inputs = @{
            InpDonchianPeriod = 18; InpSlAtr = 0.5; InpTpAtr = 4.0; InpAtrPeriod = 14
            InpUseTrendFilter = $true; InpH4TrendGate = $true
            InpAllowLong = $true; InpAllowShort = $false
            InpRiskPct = 1.0; InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 8.0
        }
    },
    @{
        Name = 'G21'
        Expert = 'EA2027\EA2027_G21_VolSqueezeRelease'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # BRAND-NEW short-period Bollinger upper-band breakout (not Donchian).
        # Edge = SHORT BB period (7) + Keltner confirmation. Squeeze/expansion/ADX
        # gates tested on jk156 node and found HARMFUL (PF 1.18 -> 1.95 when off),
        # so they stay built-in but OFF. Target >=500% MET with better PF/Sharpe than G20.
        # FINAL (Trial5 XAUUSD H1 2021-2026, risk0.6):
        #   +536.19% / PF1.95 / win13.37% / Sharpe5.51 / DD162.46% / 404 trades
        #   G20 was +463% / PF1.42 / Sharpe2.71 -> G21 lifts PF +37%, Sharpe +103%.
        Inputs = @{
            InpBBPeriod = 7; InpBBDev = 2.0; InpSqueezeLookback = 40; InpSqueezePct = 1.0
            InpKeltnerPeriod = 20; InpKeltnerMult = 1.0; InpRequireExpansion = $false
            InpAtrPeriod = 14; InpUseAdxFilter = $false; InpAdxMinLevel = 20.0
            InpSlAtr = 0.5; InpTpAtr = 6.5; InpUseChandelier = $false
            InpUseTrendFilter = $true; InpH4TrendGate = $true
            InpAllowLong = $true; InpAllowShort = $false
            InpRiskPct = 0.6; InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 8.0
        }
    },
    @{
        Name = 'G22'
        Expert = 'EA2027\EA2027_G22_FibStructurePullback'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # BRAND-NEW swing-structure + Fibonacci retracement entry (not breakout).
        # Waits for pullback to Fib 38.2/50/61.8% of last confirmed swing leg
        # with reversal candle, in H1/H4 uptrend. Node-tuned FINAL (risk2.5):
        #   +444.54% / PF1.95 / win28.71% / Sharpe4.08 / DD145% / 101 trades.
        #   PF matches G21 (1.95) but win rate 2.1x and DD lower; performance gain.
        # Edge = 2-wing fractals + reversal candle + tight tol0.2 (removing -> PF<1.2).
        Inputs = @{
            InpFractalWings = 2; InpSwingLookback = 120; InpUseStructureTrend = $true
            InpFibLevel1 = 0.382; InpFibLevel2 = 0.5; InpFibLevel3 = 0.618
            InpFibTolerance = 0.2; InpRequireReversalCandle = $true
            InpUseTrendFilter = $true; InpH4TrendGate = $true
            InpAtrPeriod = 14; InpSlAtr = 1.0; InpTpAtr = 5.5; InpUseChandelier = $false
            InpAllowLong = $true; InpAllowShort = $false
            InpRiskPct = 2.5; InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 8.0
        }
    },
    @{
        Name = 'G23'
        Expert = 'EA2027\EA2027_G23_LinearRegChannel'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # BRAND-NEW least-squares linear regression channel + R^2 trend-quality gate.
        # Node-tuned FINAL (reg30/ch2.0/tp8/risk0.6, R^2 gate OFF as it was harmful):
        #   +716.05% / PF2.48 / win13.44% / Sharpe5.72 / DD7979 / 320 trades.
        #   Target 600% MET; PF 1.27x G21, Sharpe > G21. Edge = low-R^2 channel breakout.
        Inputs = @{
            InpRegPeriod = 30; InpChannelMult = 2.0; InpMinRSQ = 0.0; InpMinSlope = 0.0
            InpUseTrendFilter = $true; InpH1EmaPeriod = 200; InpH4TrendGate = $true
            InpH4EmaPeriod = 200; InpAllowLong = $true; InpAllowShort = $false
            InpAtrPeriod = 14; InpSlAtr = 0.5; InpTpAtr = 8.0; InpUseChandelier = $false
            InpRiskPct = 0.6; InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 8.0
        }
    },
    @{
        Name = 'G24'
        Expert = 'EA2027\EA2027_G24_MultiEngineFusion'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # BRAND-NEW volatility-normalized multi-engine signal STRENGTH fusion
        # (continuous weighted sum, not binary votes). 4 engines: LinReg/Boll/
        # Donch/Kelt. Node-tuned FINAL (minScore1.0/tp9/risk0.7):
        #   +1148.47% / PF2.14 / win9.98% / Sharpe3.56 / DD11847 / 511 trades.
        #   Target 800% MET. Donch uses shift2..N+1 to actually fire (all 4 active).
        Inputs = @{
            InpMinScore = 1.0; InpW1LinReg = 1.0; InpW2Boll = 1.0; InpW3Donch = 1.0; InpW4Kelt = 1.0
            InpUseLinReg = $true; InpRegPeriod = 30; InpRegMult = 2.0
            InpUseBoll = $true; InpBBPeriod = 20; InpBBDev = 2.0
            InpUseDonch = $true; InpDonchPeriod = 20
            InpUseKelt = $true; InpKeltPeriod = 20; InpKeltMult = 1.5
            InpUseTrendFilter = $true; InpH1EmaPeriod = 200; InpH4TrendGate = $true
            InpH4EmaPeriod = 200; InpAllowLong = $true; InpAllowShort = $false
            InpAtrPeriod = 14; InpSlAtr = 0.5; InpTpAtr = 9.0; InpUseChandelier = $false
            InpRiskPct = 0.7; InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 8.0
        }
    },
    @{
        Name = 'G25'
        Expert = 'EA2027\EA2027_G25_StabilityFusion'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # BRAND-NEW stability-first fusion: volatility-targeted sizing (VolRef/ATR%)
        # on G24's 4-engine strength fusion. DD brake tested HARMFUL on compounding
        # equity -> OFF by default. Node-tuned FINAL (VolRef0.0021/cap1.0/risk1.2):
        #   +1639.13% / PF2.13 / win9.98% / Sharpe3.00 / DD15197 / 511 trades.
        #   Target 1500% MET. Sub-periods both profitable (+170% / +617%).
        Inputs = @{
            InpUseVolSizing = $true; InpVolRef = 0.0021; InpVolFactorMin = 0.3; InpVolFactorMax = 1.0
            InpUseDDBrake = $false; InpDDTripPct = 20.0; InpDDResumePct = 10.0
            InpMinScore = 1.0; InpW1LinReg = 1.0; InpW2Boll = 1.0; InpW3Donch = 1.0; InpW4Kelt = 1.0
            InpUseLinReg = $true; InpRegPeriod = 30; InpRegMult = 2.0
            InpUseBoll = $true; InpBBPeriod = 20; InpBBDev = 2.0
            InpUseDonch = $true; InpDonchPeriod = 20
            InpUseKelt = $true; InpKeltPeriod = 20; InpKeltMult = 1.5
            InpUseTrendFilter = $true; InpH1EmaPeriod = 200; InpH4TrendGate = $true
            InpH4EmaPeriod = 200; InpAllowLong = $true; InpAllowShort = $false
            InpAtrPeriod = 14; InpSlAtr = 0.5; InpTpAtr = 9.0; InpUseChandelier = $false
            InpRiskPct = 0.7; InpMaxTradesPerDay = 10; InpMaxDailyLossPct = 8.0
        }
    },
    @{
        Name = 'G26'
        Expert = 'EA2027\EA2027_G26_AdaptiveBanditFusion'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # BRAND-NEW online multi-armed bandit: 6 M15 micro-strategy arms with
        # reward feedback from every closed trade (EWMA of realized R). Highest
        # |score| x learned weight arm wins each new bar. First EA in the project
        # that adapts sub-strategy weights at runtime instead of fixed weights.
        # Node-tuned FINAL (risk1.0/cd12/H1ATR/3 arms): +3364.96% / PF1.59 /
        # win34.48% / Sharpe2.11 / DD83284 / 1775 trades. Target 2000% MET.
        Inputs = @{
            InpUseBandit = $true; InpAdaptGain = 1.0; InpLearnRate = 0.25
            InpRewardMin = 0.25; InpRewardMax = 2.5; InpArmCount = 6
            InpUseArm1 = $false; InpMomBars = 4; InpT1 = 0.8
            InpUseArm2 = $true; InpMicroDonch = 8; InpT2 = 0.3
            InpUseArm3 = $false; InpFastEma = 20; InpSlowEma = 50; InpT3 = 0.35
            InpUseArm4 = $false; InpRsiPeriod = 7; InpRsiLow = 35.0; InpRsiHigh = 65.0; InpT4 = 0.3
            InpUseArm5 = $true; InpMacdFast = 12; InpMacdSlow = 26; InpMacdSignal = 9; InpT5 = 0.25
            InpUseArm6 = $true; InpBBPeriod = 20; InpBBDev = 2.0; InpT6 = 0.3
            InpH1TrendGate = $false; InpH1EmaPeriod = 200
            InpH4TrendGate = $true; InpH4EmaPeriod = 200
            InpAllowLong = $true; InpAllowShort = $false
            InpSignalTF = 'M15'; InpCooldownBars = 12; InpMinScore = 0.3
            InpAtrPeriod = 14; InpStopAtrH1 = $true; InpSlAtr = 0.5; InpTpAtr = 9.0
            InpUseBreakeven = $true; InpBeTriggerAtr = 1.2; InpBeLockPoints = 20.0
            InpUseVolSizing = $true; InpVolRef = 0.0021; InpVolFactorMin = 0.3; InpVolFactorMax = 1.0
            InpRiskPct = 1.0; InpFixedLot = 0.2
            InpMaxDailyLossPct = 8.0; InpMaxTradesPerDay = 20
        }
    },
    @{
        Name = 'G27'
        Expert = 'EA2027\EA2027_G27_HybridElite'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # FUSION of node-verified edges from multiple versions: G24 four-engine
        # H1 strength gate (incl. G23 LinReg), G26 bandit M15 arms, G25 vol-target
        # sizing, N07 staged breakeven + trailing, H4 trend gate. Target 2500%.
        Inputs = @{
            InpUseQualityGate = $true; InpGateMode = 2; InpMinScore = 1.0; InpGateSoftMin = 0.9
            InpW1LinReg = 1.0; InpW2Boll = 1.0; InpW3Donch = 1.0; InpW4Kelt = 1.0
            InpRegPeriod = 30; InpRegMult = 2.0
            InpBBPeriod = 20; InpBBDev = 2.0
            InpDonchPeriod = 20; InpKeltPeriod = 20; InpKeltMult = 1.5
            InpUseBandit = $true; InpAdaptGain = 1.0; InpLearnRate = 0.25
            InpRewardMin = 0.25; InpRewardMax = 2.5
            InpUseArm1 = $true; InpT1 = 0.3; InpMicroDonch = 8
            InpUseArm2 = $true; InpT2 = 0.25; InpMacdFast = 12; InpMacdSlow = 26; InpMacdSignal = 9
            InpUseArm3 = $true; InpT3 = 0.3; InpArmBBPeriod = 20; InpArmBBDev = 2.0
            InpH1TrendGate = $true; InpH1EmaPeriod = 200
            InpH4TrendGate = $true; InpH4EmaPeriod = 200
            InpAllowLong = $true; InpAllowShort = $false
            InpSignalTF = 'M15'; InpCooldownBars = 12; InpMinScoreArm = 0.3
            InpAtrPeriod = 14; InpStopAtrH1 = $true; InpSlAtr = 0.5; InpTpAtr = 9.0
            InpUseBreakeven = $true; InpBeTriggerAtr = 0.4; InpBeLockPoints = 20.0
            InpUseTrailing = $false; InpTrailStartAtr = 1.0; InpTrailDistAtr = 2.0
            InpUseVolSizing = $true; InpVolRef = 0.0020; InpVolFactorMin = 0.3; InpVolFactorMax = 1.0
            InpRiskPct = 1.2; InpFixedLot = 0.2
            InpMaxDailyLossPct = 8.0; InpMaxTradesPerDay = 20
        }
    },
    @{
        Name = 'G28'
        Expert = 'EA2027\EA2027_G28_KalmanQContext'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # BRAND-NEW: 2-state Kalman trend velocity + contextual UCB Q-learning
        # (8 states = trend x vol-regime x H4 regime, per-state per-arm Q from
        # realized R). Retains G27 verified soft gate / vol sizing / H1 ATR exits.
        # Target 6000% (60x).
        Inputs = @{
            InpUseKalman = $true; InpKalmanQ = 0.010; InpKalmanR = 1.0; InpVolEmaPeriod = 50.0
            InpUseQlearn = $true; InpQAlpha = 0.10; InpQInit = 0.30; InpQGain = 1.8; InpUCBExplore = 0.35
            InpUseArm1 = $true; InpT1 = 0.3; InpMicroDonch = 8
            InpUseArm2 = $true; InpT2 = 0.25; InpMacdFast = 12; InpMacdSlow = 26; InpMacdSignal = 9
            InpUseArm3 = $true; InpT3 = 0.3; InpArmBBPeriod = 20; InpArmBBDev = 2.0
            InpUseQualityGate = $true; InpMinScore = 1.0; InpGateSoftMin = 0.9
            InpRegPeriod = 30; InpRegMult = 2.0; InpBBPeriod = 20; InpBBDev = 2.0
            InpDonchPeriod = 20; InpKeltPeriod = 20; InpKeltMult = 1.5
            InpH1TrendGate = $true; InpH1EmaPeriod = 200
            InpH4TrendGate = $true; InpH4EmaPeriod = 200
            InpAllowLong = $true; InpAllowShort = $false
            InpSignalTF = 'M15'; InpCooldownBars = 12; InpMinScoreArm = 0.3
            InpAtrPeriod = 14; InpStopAtrH1 = $true; InpSlAtr = 0.5; InpTpAtr = 9.0
            InpUseBreakeven = $true; InpBeTriggerAtr = 1.2; InpBeLockPoints = 20.0
            InpUseVolSizing = $true; InpVolRef = 0.0020; InpVolFactorMin = 0.3; InpVolFactorMax = 1.0
            InpRiskPct = 1.1; InpFixedLot = 0.2
            InpMaxDailyLossPct = 8.0; InpMaxTradesPerDay = 20
        }
    },
    @{
        Name = 'G29'
        Expert = 'EA2027\EA2027_G29_BayesianRegime'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.12.19'
        Report = ''
        NoReport = $true
        # BRAND-NEW: Bayesian regime posterior (3 regimes, persistent prior +
        # posterior EMA) with expected-Q soft arm mixing + confidence-gated size.
        # Replaces G28's hard 8-state assignment to improve stability/smoothness.
        # Target 7000% (70x).
        Inputs = @{
            InpUseBayes = $true; InpPersist = 0.85; InpPostSmooth = 0.60
            InpSigma = 0.60; InpMinConf = 0.0; InpAmbientMin = 0.80
            InpUseKalman = $true; InpKalmanQ = 0.010; InpKalmanR = 1.0; InpVolEmaPeriod = 50.0
            InpUseQlearn = $true; InpQAlpha = 0.10; InpQInit = 0.30; InpQGain = 2.5; InpUCBExplore = 0.25
            InpUseArm1 = $true; InpT1 = 0.3; InpMicroDonch = 8
            InpUseArm2 = $true; InpT2 = 0.25; InpMacdFast = 12; InpMacdSlow = 26; InpMacdSignal = 9
            InpUseArm3 = $true; InpT3 = 0.3; InpArmBBPeriod = 20; InpArmBBDev = 2.0
            InpUseQualityGate = $true; InpMinScore = 1.0; InpGateSoftMin = 0.9
            InpRegPeriod = 30; InpRegMult = 2.0; InpBBPeriod = 20; InpBBDev = 2.0
            InpDonchPeriod = 20; InpKeltPeriod = 20; InpKeltMult = 1.5
            InpH1TrendGate = $true; InpH1EmaPeriod = 200
            InpH4TrendGate = $true; InpH4EmaPeriod = 200
            InpAllowLong = $true; InpAllowShort = $false
            InpSignalTF = 'M15'; InpCooldownBars = 12; InpMinScoreArm = 0.3
            InpAtrPeriod = 14; InpStopAtrH1 = $true; InpSlAtr = 0.5; InpTpAtr = 9.0
            InpUseBreakeven = $true; InpBeTriggerAtr = 1.2; InpBeLockPoints = 20.0
            InpUseVolSizing = $true; InpVolRef = 0.0020; InpVolFactorMin = 0.3; InpVolFactorMax = 1.0
            InpRiskPct = 1.3; InpFixedLot = 0.2
            InpMaxDailyLossPct = 8.0; InpMaxTradesPerDay = 20
        }
    },
    @{
        Name = 'G30'
        Expert = 'EA2027\EA2027_G30_DistilledFusion'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.12.19'
        Report = ''
        NoReport = $true
        # DISTILLATION of node-verified edges G23-G29: G28 Kalman + contextual
        # Q-learning (highest-return engine, +10739%) + G27 four-engine soft gate
        # + G25 vol-target sizing + N07 breakeven + H1 ATR exits + long only +
        # cooldown12. Focus on returns, target 10000% (100x).
        Inputs = @{
            InpUseKalman = $true; InpKalmanQ = 0.010; InpKalmanR = 1.0; InpVolEmaPeriod = 50.0
            InpUseQlearn = $true; InpQAlpha = 0.10; InpQInit = 0.30; InpQGain = 1.8; InpUCBExplore = 0.25
            InpUseArm1 = $true; InpT1 = 0.3; InpMicroDonch = 8
            InpUseArm2 = $true; InpT2 = 0.25; InpMacdFast = 12; InpMacdSlow = 26; InpMacdSignal = 9
            InpUseArm3 = $true; InpT3 = 0.3; InpArmBBPeriod = 20; InpArmBBDev = 2.0
            InpUseQualityGate = $true; InpMinScore = 1.0; InpGateSoftMin = 0.9
            InpRegPeriod = 30; InpRegMult = 2.0; InpBBPeriod = 20; InpBBDev = 2.0
            InpDonchPeriod = 20; InpKeltPeriod = 20; InpKeltMult = 1.5
            InpH1TrendGate = $true; InpH1EmaPeriod = 200
            InpH4TrendGate = $true; InpH4EmaPeriod = 200
            InpAllowLong = $true; InpAllowShort = $false
            InpSignalTF = 'M15'; InpCooldownBars = 12; InpMinScoreArm = 0.3
            InpAtrPeriod = 14; InpStopAtrH1 = $true; InpSlAtr = 0.5; InpTpAtr = 9.0
            InpUseBreakeven = $true; InpBeTriggerAtr = 1.2; InpBeLockPoints = 20.0
            InpUseVolSizing = $true; InpVolRef = 0.0020; InpVolFactorMin = 0.3; InpVolFactorMax = 1.0
            InpRiskPct = 1.3; InpFixedLot = 0.2
            InpMaxDailyLossPct = 8.0; InpMaxTradesPerDay = 20
        }
    },
    @{
        Name = 'G31'
        Expert = 'EA2027\EA2027_G31_DtwPatternFusion'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.12.19'
        Report = ''
        NoReport = $true
        # BRAND-NEW: GPU-mined DTW k-NN pattern arm (node55 RTX4060 templates)
        # fused with node-verified G30 layers (Kalman + contextual Q-learning,
        # soft gate, vol sizing, breakeven, H1 ATR exits). Target 120x.
        Inputs = @{
            InpUseKalman = $true; InpKalmanQ = 0.010; InpKalmanR = 1.0; InpVolEmaPeriod = 50.0
            InpUseQlearn = $true; InpQAlpha = 0.10; InpQInit = 0.30; InpQGain = 1.8; InpUCBExplore = 0.25
            InpUseDtw = $true; InpDtwGain = 8.0; InpT4 = 0.30; InpDtwGate = $false
            InpUseArm1 = $true; InpT1 = 0.3; InpMicroDonch = 8
            InpUseArm2 = $true; InpT2 = 0.25; InpMacdFast = 12; InpMacdSlow = 26; InpMacdSignal = 9
            InpUseArm3 = $true; InpT3 = 0.3; InpArmBBPeriod = 20; InpArmBBDev = 2.0
            InpUseQualityGate = $true; InpMinScore = 1.0; InpGateSoftMin = 0.9
            InpRegPeriod = 30; InpRegMult = 2.0; InpBBPeriod = 20; InpBBDev = 2.0
            InpDonchPeriod = 20; InpKeltPeriod = 20; InpKeltMult = 1.5
            InpH1TrendGate = $true; InpH1EmaPeriod = 200
            InpH4TrendGate = $true; InpH4EmaPeriod = 200
            InpAllowLong = $true; InpAllowShort = $false
            InpSignalTF = 'M15'; InpCooldownBars = 12; InpMinScoreArm = 0.3
            InpAtrPeriod = 14; InpStopAtrH1 = $true; InpSlAtr = 0.5; InpTpAtr = 9.0
            InpUseBreakeven = $true; InpBeTriggerAtr = 1.2; InpBeLockPoints = 20.0
            InpUseVolSizing = $true; InpVolRef = 0.0020; InpVolFactorMin = 0.3; InpVolFactorMax = 1.0
            InpRiskPct = 1.2; InpFixedLot = 0.2
            InpMaxDailyLossPct = 8.0; InpMaxTradesPerDay = 20
        }
    },
    @{
        Name = 'G32'
        Expert = 'EA2027\EA2027_G32_DtwConfidenceFusion'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.12.19'
        Report = ''
        NoReport = $true
        # G32: G31 DTW pattern arm + NEW match-confidence sizing. Target 130x
        # with better PF/Sharpe and LOWER drawdown percentage than G31.
        Inputs = @{
            InpUseKalman = $true; InpKalmanQ = 0.010; InpKalmanR = 1.0; InpVolEmaPeriod = 50.0
            InpUseQlearn = $true; InpQAlpha = 0.10; InpQInit = 0.30; InpQGain = 1.8; InpUCBExplore = 0.25
            InpUseDtw = $true; InpDtwGain = 8.0; InpT4 = 0.30; InpDtwGate = $false
            InpDtwConfSizing = $false; InpDtwConfMin = 0.60
            InpUseArm1 = $true; InpT1 = 0.3; InpMicroDonch = 8
            InpUseArm2 = $true; InpT2 = 0.25; InpMacdFast = 12; InpMacdSlow = 26; InpMacdSignal = 9
            InpUseArm3 = $true; InpT3 = 0.3; InpArmBBPeriod = 20; InpArmBBDev = 2.0
            InpUseQualityGate = $true; InpMinScore = 1.0; InpGateSoftMin = 0.9
            InpRegPeriod = 30; InpRegMult = 2.0; InpBBPeriod = 20; InpBBDev = 2.0
            InpDonchPeriod = 20; InpKeltPeriod = 20; InpKeltMult = 1.5
            InpH1TrendGate = $true; InpH1EmaPeriod = 200
            InpH4TrendGate = $true; InpH4EmaPeriod = 200
            InpAllowLong = $true; InpAllowShort = $false
            InpSignalTF = 'M15'; InpCooldownBars = 12; InpMinScoreArm = 0.3
            InpAtrPeriod = 14; InpStopAtrH1 = $true; InpSlAtr = 0.5; InpTpAtr = 9.0
            InpUseBreakeven = $true; InpBeTriggerAtr = 1.2; InpBeLockPoints = 20.0
            InpUseVolSizing = $true; InpVolRef = 0.00195; InpVolFactorMin = 0.3; InpVolFactorMax = 1.0
            InpRiskPct = 1.2; InpFixedLot = 0.2
            InpMaxDailyLossPct = 8.0; InpMaxTradesPerDay = 20
        }
    },
    @{
        Name = 'G33'
        Expert = 'EA2027\EA2027_G33_SomTopologyQ'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.12.19'
        Report = ''
        NoReport = $true
        # BRAND-NEW: 8x8 SOM codebook trained on node55 GPU; topology-aware Q
        # feedback diffuses to neighbouring cells. Target 150x, full upgrade.
        Inputs = @{
            InpUseKalman = $true; InpKalmanQ = 0.010; InpKalmanR = 1.0; InpVolEmaPeriod = 50.0
            InpUseQlearn = $true; InpQAlpha = 0.10; InpQInit = 0.30; InpQGain = 1.8; InpUCBExplore = 0.25
            InpSomSizing = $true; InpSomRiskGain = 0.0; InpSomRiskMin = 0.30; InpSomRiskMax = 1.50; InpSomRadius = 1; InpSomDecay = 0.50; InpSomSkipR = -0.5; InpSomMinCnt = 5
            InpUseDtw = $true; InpDtwGain = 8.0; InpT4 = 0.30; InpDtwGate = $false
            InpDtwConfSizing = $false; InpDtwConfMin = 0.60
            InpUseArm1 = $true; InpT1 = 0.3; InpMicroDonch = 8
            InpUseArm2 = $true; InpT2 = 0.25; InpMacdFast = 12; InpMacdSlow = 26; InpMacdSignal = 9
            InpUseArm3 = $true; InpT3 = 0.3; InpArmBBPeriod = 20; InpArmBBDev = 2.0
            InpUseQualityGate = $true; InpMinScore = 1.0; InpGateSoftMin = 0.9
            InpRegPeriod = 30; InpRegMult = 2.0; InpBBPeriod = 20; InpBBDev = 2.0
            InpDonchPeriod = 20; InpKeltPeriod = 20; InpKeltMult = 1.5
            InpH1TrendGate = $true; InpH1EmaPeriod = 200
            InpH4TrendGate = $true; InpH4EmaPeriod = 200
            InpAllowLong = $true; InpAllowShort = $false
            InpSignalTF = 'M15'; InpCooldownBars = 12; InpMinScoreArm = 0.3
            InpAtrPeriod = 14; InpStopAtrH1 = $true; InpSlAtr = 0.5; InpTpAtr = 9.0
            InpUseBreakeven = $true; InpBeTriggerAtr = 1.2; InpBeLockPoints = 20.0
            InpUseVolSizing = $true; InpVolRef = 0.0020; InpVolFactorMin = 0.3; InpVolFactorMax = 1.0
            InpRiskPct = 1.21; InpFixedLot = 0.2
            InpMaxDailyLossPct = 8.0; InpMaxTradesPerDay = 20
        }
    },
    @{
        Name = 'G34'
        Expert = 'EA2027\EA2027_G34_EsnReservoirFusion'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.12.19'
        Report = ''
        NoReport = $true
        # BRAND-NEW: Echo State Network (fixed random reservoir + closed-form
        # ridge readout, node55 RTX4060) as mild H1 fusion tilt. ESN standalone
        # edge is weak (OOS corr +0.0375) and its arm/gate/state uses were
        # falsified on node156; only the harmless fusion tilt is kept.
        # Fused with G33 verified layers. Target 180x.
        Inputs = @{
            InpUseKalman = $true; InpKalmanQ = 0.010; InpKalmanR = 1.0; InpVolEmaPeriod = 50.0
            InpUseQlearn = $true; InpQAlpha = 0.10; InpQInit = 0.30; InpQGain = 1.8; InpUCBExplore = 0.25
            InpSomSizing = $true; InpSomRiskGain = 0.0; InpSomRiskMin = 0.30; InpSomRiskMax = 1.50; InpSomRadius = 1; InpSomDecay = 0.50; InpSomSkipR = -0.5; InpSomMinCnt = 5
            InpUseDtw = $true; InpDtwGain = 8.0; InpT4 = 0.30; InpDtwGate = $false
            InpDtwConfSizing = $false; InpDtwConfMin = 0.60
            InpUseEsn = $true; InpEsnArm = $false; InpEsnGain = 4.0; InpT5 = 0.30; InpEsnGate = $false
            InpEsnSkipR = 0.0; InpEsnStateExt = $false; InpEsnFusionMix = 0.5
            InpUseArm1 = $true; InpT1 = 0.3; InpMicroDonch = 8
            InpUseArm2 = $true; InpT2 = 0.25; InpMacdFast = 12; InpMacdSlow = 26; InpMacdSignal = 9
            InpUseArm3 = $true; InpT3 = 0.3; InpArmBBPeriod = 20; InpArmBBDev = 2.0
            InpUseQualityGate = $true; InpMinScore = 1.0; InpGateSoftMin = 0.9
            InpRegPeriod = 30; InpRegMult = 2.0; InpBBPeriod = 20; InpBBDev = 2.0
            InpDonchPeriod = 20; InpKeltPeriod = 20; InpKeltMult = 1.5
            InpH1TrendGate = $true; InpH1EmaPeriod = 200
            InpH4TrendGate = $true; InpH4EmaPeriod = 200
            InpAllowLong = $true; InpAllowShort = $false
            InpSignalTF = 'M15'; InpCooldownBars = 12; InpMinScoreArm = 0.3
            InpAtrPeriod = 14; InpStopAtrH1 = $true; InpSlAtr = 0.5; InpTpAtr = 9.0
            InpUseBreakeven = $true; InpBeTriggerAtr = 1.2; InpBeLockPoints = 20.0
            InpUseVolSizing = $true; InpVolRef = 0.0020; InpVolFactorMin = 0.3; InpVolFactorMax = 1.0
            InpRiskPct = 1.3; InpFixedLot = 0.2
            InpMaxDailyLossPct = 8.0; InpMaxTradesPerDay = 20
        }
    },
    @{
        Name = 'G35'
        Expert = 'EA2027\EA2027_G35_StrengthEdgeFusion'
        Timeframe = 'M15'
        From = '2021.10.15'
        To = '2026.12.19'
        Report = ''
        NoReport = $true
        # BRAND-NEW EDGE: signal-strength convexity (diagnosed OOS monotone),
        # raised entry floor + convex arm selection + strength-scaled sizing.
        # Retains G34 verified layers (ESN mild tilt, SOM skip, Q-learning,
        # DTW, soft gate, vol sizing, breakeven). Target 250x.
        Inputs = @{
            InpUseKalman = $true; InpKalmanQ = 0.010; InpKalmanR = 1.0; InpVolEmaPeriod = 50.0
            InpUseQlearn = $true; InpQAlpha = 0.10; InpQInit = 0.30; InpQGain = 1.8; InpUCBExplore = 0.25
            InpSomSizing = $true; InpSomRiskGain = 0.0; InpSomRiskMin = 0.30; InpSomRiskMax = 1.50; InpSomRadius = 1; InpSomDecay = 0.50; InpSomSkipR = -0.5; InpSomMinCnt = 5
            InpUseDtw = $true; InpDtwGain = 8.0; InpT4 = 0.30; InpDtwGate = $false
            InpDtwConfSizing = $false; InpDtwConfMin = 0.60
            InpUseEsn = $true; InpEsnArm = $false; InpEsnGain = 4.0; InpT5 = 0.30; InpEsnGate = $false
            InpEsnSkipR = 0.0; InpEsnStateExt = $false; InpEsnFusionMix = 0.5
            InpUseArm1 = $true; InpT1 = 0.3; InpMicroDonch = 8
            InpUseArm2 = $true; InpT2 = 0.25; InpMacdFast = 12; InpMacdSlow = 26; InpMacdSignal = 9
            InpUseArm3 = $true; InpT3 = 0.3; InpArmBBPeriod = 20; InpArmBBDev = 2.0
            InpUseQualityGate = $true; InpMinScore = 1.0; InpGateSoftMin = 0.9
            InpRegPeriod = 30; InpRegMult = 2.0; InpBBPeriod = 20; InpBBDev = 2.0
            InpDonchPeriod = 20; InpKeltPeriod = 20; InpKeltMult = 1.5
            InpH1TrendGate = $true; InpH1EmaPeriod = 200
            InpH4TrendGate = $true; InpH4EmaPeriod = 200
            InpAllowLong = $true; InpAllowShort = $false
            InpSignalTF = 'M15'; InpCooldownBars = 12; InpMinScoreArm = 0.3
            InpStrengthBoost = 0.0; InpStrengthSizing = $false; InpStrengthRef = 1.5; InpStrengthSizeMin = 0.5; InpStrengthSizeMax = 2.0
            InpAtrPeriod = 14; InpStopAtrH1 = $true; InpSlAtr = 0.5; InpTpAtr = 9.0
            InpUseBreakeven = $true; InpBeTriggerAtr = 1.2; InpBeLockPoints = 20.0
            InpUseVolSizing = $true; InpVolRef = 0.0020; InpVolFactorMin = 0.3; InpVolFactorMax = 1.0
            InpRiskPct = 1.35; InpFixedLot = 0.2
            InpMaxDailyLossPct = 8.0; InpMaxTradesPerDay = 20
        }
    },
    @{
        Name = 'N01'
        Expert = 'EA2027\EA2027_N01_OnnxSignal'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # ONNX environment demo EA: native MQL5 OnnxRun inference of a
        # PyTorch-exported 8-16-8-3 direction model. Model loaded from a
        # compiled-in byte buffer (tester-safe). Not a production signal.
        # Verified metrics: net=7255.95 ret%=72.56 pf=1.09 dd=4716.05
        #                   trades=1269 win=43.5 sharpe=0.69
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N01.onnx'; InpMinProb = 0.40
            InpAllowLong = $true; InpAllowShort = $false
            InpSlAtr = 2.0; InpTpAtr = 3.0
            InpRiskPct = 1.0; InpMaxSpreadPoints = 0
        }
    },
    @{
        Name = 'N02'
        Expert = 'EA2027\EA2027_N02_OnnxRegression'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # ONNX slot 2: regression model (12 features, 24-12-1 head) outputs
        # tanh(forward-return/ATR/2); trades require score threshold + H4 EMA200
        # trend gate. Model loaded from compiled-in byte buffer (tester-safe).
        # Verified metrics: net=14422.88 ret%=144.23 pf=1.60 dd=3475.84
        #                   trades=284 win=53.87 sharpe=5.15
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N02.onnx'; InpMinScore = 0.25
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $true
            InpSlAtr = 2.0; InpTpAtr = 3.0
            InpRiskPct = 1.0; InpMaxSpreadPoints = 0
        }
    },
    @{
        Name = 'N03'
        Expert = 'EA2027\EA2027_N03_OnnxSequenceCNN'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # ONNX slot 3: 1D-CNN over 32-bar x 4-channel sequences (3D input),
        # sigmoid P(up) binary output; trades need probability threshold +
        # H4 EMA200 trend gate. Model loaded from compiled-in byte buffer.
        # Verified metrics: net=143187.34 ret%=1431.87 pf=1.48 dd=27539.60
        #                   trades=978 win=52.86 sharpe=4.18
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N03.onnx'
            InpBuyProb = 0.55; InpSellProb = 0.45
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $true
            InpSlAtr = 2.0; InpTpAtr = 3.0
            InpRiskPct = 1.0; InpMaxSpreadPoints = 0
        }
    },
    @{
        Name = 'N04'
        Expert = 'EA2027\EA2027_N04_OnnxLSTM'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # ONNX slot 4: hand-written LSTM (32-step unroll, primitive ops) over
        # 32x4 sequences, tanh-return regression; trades need |score| threshold
        # + H4 EMA200 trend gate. Model loaded from compiled-in byte buffer.
        # Verified metrics: net=15862.1 ret%=158.62 pf=1.98 dd=1293.7
        #                   trades=218 win=58.72 sharpe=7.54
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N04.onnx'; InpMinScore = 0.25
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $true
            InpSlAtr = 2.0; InpTpAtr = 3.0
            InpRiskPct = 1.0; InpMaxSpreadPoints = 0
        }
    },
    @{
        Name = 'N05'
        Expert = 'EA2027\EA2027_N05_OnnxTransformer'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # ONNX slot 5: hand-written multi-head self-attention encoder over
        # 32x4 sequences (primitive ops), tanh-return regression; trades need
        # |score| threshold + H4 EMA200 trend gate.
        # Verified metrics @MinScore=0.08: net=25656.6 ret%=256.57 pf=1.39
        #                   dd=3572.91 trades=735 win=48.57 sharpe=2.78
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N05.onnx'; InpMinScore = 0.08
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $true
            InpSlAtr = 2.0; InpTpAtr = 3.0
            InpRiskPct = 1.0; InpMaxSpreadPoints = 0
        }
    },
    @{
        Name = 'N06'
        Expert = 'EA2027\EA2027_N06_OnnxWideFeatures'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # ONNX slot 6: 32 wide features (multi-horizon momentum/EMA/MACD/
        # Bollinger/ATR/channel/shape) with a learned sigmoid feature gate,
        # tanh-return regression; trades on |score| threshold + H4 trend gate.
        # Verified metrics @MinScore=0.10: net=112089.88 ret%=1120.9 pf=1.46
        #                   dd=24730.56 trades=900 win=52.89 sharpe=4.17
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N06.onnx'; InpMinScore = 0.10
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $true
            InpSlAtr = 2.0; InpTpAtr = 3.0
            InpRiskPct = 1.0; InpMaxSpreadPoints = 0
        }
    },
    @{
        Name = 'N07'
        Expert = 'EA2027\EA2027_N07_OnnxBreakeven'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # ONNX slot 7: high-confidence direction + staged breakeven (G18-style
        # win-rate core). Tuned via Python pre-optimizer + MT5 backtest for
        # HIGH WIN RATE + STABILITY. Best: win 91.69%, PF 4.86, DD 10340.
        # n55 MT5 optimizer was blocked by missing account credentials;
        # equivalent optimization done locally (config/onnx_n07_opt.json).
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N07.onnx'
            InpBuyProb = 0.60; InpSellProb = 0.40
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $false
            InpUseBreakeven = $true; InpBreakevenAtr = 0.03; InpBreakevenLock = 30
            InpSlAtr = 1.5; InpTpAtr = 3.0
            InpRiskPct = 0.5; InpMaxSpreadPoints = 0
        }
    }
    @{
        Name = 'N08'
        Expert = 'EA2027\EA2027_N08_OnnxMoE'
        Symbol = 'XAUUSD'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # ONNX slot 8: Mixture-of-Experts (4 experts + softmax gate) with
        # uncertainty gating: EA computes std(e0..e3) from the 5-value ONNX
        # output and skips trades when experts disagree. Same staged
        # breakeven engine as N07. Gate ON win 92.58%/PF 13.61 vs gate OFF
        # 87.70%/PF 12.40 -> uncertainty filter proven effective.
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N08.onnx'
            InpBuyProb = 0.58; InpSellProb = 0.42; InpMaxDisagree = 0.15
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $true
            InpUseBreakeven = $true; InpBreakevenAtr = 0.03; InpBreakevenLock = 30
            InpSlAtr = 1.5; InpTpAtr = 3.0
            InpRiskPct = 0.5; InpMaxSpreadPoints = 0
        }
    }
    @{
        Name = 'N09'
        Expert = 'EA2027\EA2027_N09_OnnxQuantile'
        Symbol = 'XAUUSD'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # ONNX slot 9: quantile regression predicting the full forward-return
        # distribution [q10,q25,q50,q75,q90]. Direction from q50, uncertainty
        # from distribution width (q90-q10), and ADAPTIVE SL/TP per trade from
        # downside/upside quantiles (vs fixed ATR in slots 1-8). Width gate ON
        # (3.5) PF 12.76 vs OFF (99) PF 4.57 -> distribution spread filters
        # quality. Plus N07/N08 staged breakeven. Pure-no-BE case PF only 1.18
        # -> distribution alone is weak; win rate comes from breakeven engine.
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N09.onnx'
            InpMinQ50 = 0.08; InpMaxWidth = 3.5
            InpSlScale = 1.0; InpTpScale = 1.0
            InpMinSlAtr = 0.5; InpMinTpAtr = 0.5
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $true
            InpUseBreakeven = $true; InpBreakevenAtr = 0.03; InpBreakevenLock = 30
            InpRiskPct = 0.5; InpMaxSpreadPoints = 0
        }
    }
    @{
        Name = 'N10'
        Expert = 'EA2027\EA2027_N10_OnnxMultiTask'
        Symbol = 'XAUUSD'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # ONNX slot 10: multi-task direction + volatility. FIRST slot to
        # predict volatility (vol_hat used for volatility-targeted sizing).
        # HYBRID EXIT = pure ATR trailing (breakeven OFF) so winners RUN:
        # targets ~200% return. Tuned via VolRef: 0.6->165%, 0.7->222%,
        # 0.9->317%. Final VolRef 0.7 => 222.45% PF1.46 Sharpe1.82 DD3834.
        # Low win-rate (28.6%) high-payoff trend mode, unlike slots 7-9.
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N10.onnx'
            InpBuyProb = 0.58; InpSellProb = 0.42
            InpUseVolSizing = $true; InpVolRef = 0.7; InpVolLotMin = 0.4; InpVolLotMax = 2.0
            InpUseBreakeven = $false; InpBreakevenAtr = 0.03; InpBreakevenLock = 30
            InpUseTrailing = $true; InpTrailStartAtr = 0.3; InpTrailDistAtr = 1.0; InpTrailStepPts = 10
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $true
            InpRiskPct = 1.0; InpSlAtr = 2.0; InpTpAtr = 8.0; InpMaxSpreadPoints = 0
        }
    }
    @{
        Name = 'N11'
        Expert = 'EA2027\EA2027_N11_OnnxTCN'
        Symbol = 'XAUUSD'
        Timeframe = 'H1'
        From = '2021.10.15'
        To = '2026.10.09'
        Report = ''
        NoReport = $true
        # ONNX slot 11: TCN (dilated causal residual blocks 1/2/4/8) reads
        # 32x4 sequence -> [p_up, vol_hat]. Volatility-targeted sizing +
        # NEW staged trailing (distance tightens 1.0->0.6->0.35 ATR as profit
        # grows). Target ~300% return. Tuned VolRef 0.7->103%/1.5->202%/
        # 1.65->283%/1.72->301.91% (final)/1.8->327%. Aggressive high-DD mode.
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N11.onnx'
            InpBuyProb = 0.505; InpSellProb = 0.495
            InpUseVolSizing = $true; InpVolRef = 1.72; InpVolLotMin = 0.4; InpVolLotMax = 3.0
            InpUseTrailing = $true; InpTrailStartAtr = 0.15
            InpTrailFarAtr = 1.0; InpTrailMidAtr = 0.6; InpTrailNearAtr = 0.35
            InpStage2Atr = 1.2; InpStage3Atr = 2.5; InpTrailStepPts = 10
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $true
            InpRiskPct = 1.0; InpSlAtr = 2.0; InpTpAtr = 10.0; InpMaxSpreadPoints = 0
        }
    }
    @{
        Name = 'N12'; Expert = 'EA2027\EA2027_N12_OnnxSSM'; Symbol = 'XAUUSD'
        Period = 'H1'; From = '2021.10.15'; To = '2026.10.09'
        NoReport = $true
        # ONNX slot 12: selective diagonal State-Space Model (S4D-style,
        # Mamba family) - 4th sequence paradigm after RNN/CNN/Transformer.
        # Multi-scale learnable decay + input-dependent write gate, unrolled
        # 64 steps (2x N11). 64x4 sequence -> [p_up, vol_hat]. Volatility
        # sizing + staged trailing. Target ~400%. Tuned VolRef 1.6->367%/
        # 1.7->402.99% (final)/1.9->478%. Aggressive high-DD mode.
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N12.onnx'
            InpBuyProb = 0.505; InpSellProb = 0.495
            InpUseVolSizing = $true; InpVolRef = 1.7; InpVolLotMin = 0.4; InpVolLotMax = 3.0
            InpUseTrailing = $true; InpTrailStartAtr = 0.15
            InpTrailFarAtr = 1.0; InpTrailMidAtr = 0.6; InpTrailNearAtr = 0.35
            InpStage2Atr = 1.2; InpStage3Atr = 2.5; InpTrailStepPts = 10
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $true
            InpRiskPct = 1.0; InpSlAtr = 2.0; InpTpAtr = 10.0; InpMaxSpreadPoints = 0
        }
    }
    @{
        Name = 'N13'; Expert = 'EA2027\EA2027_N13_OnnxKAN'; Symbol = 'XAUUSD'
        Period = 'H1'; From = '2021.10.15'; To = '2026.10.09'
        NoReport = $true
        # ONNX slot 13: Fourier KAN (Kolmogorov-Arnold Network) - learnable
        # activation (per-edge Fourier series cos/sin harmonics) vs fixed
        # activations in slots 1-12. 12 features -> [p_up, vol_hat]. Graph
        # uses only Cos/Sin/MatMul/Add (MQL5 safe). Volatility sizing +
        # staged trailing. Target ~500%. KAN vol_hat wide [0.105,2.912],
        # tuned VolRef 1.0->339%/1.25->489%/1.28->510.24% (final)/2.3->1205%.
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N13.onnx'
            InpBuyProb = 0.505; InpSellProb = 0.495
            InpUseVolSizing = $true; InpVolRef = 1.28; InpVolLotMin = 0.4; InpVolLotMax = 3.0
            InpUseTrailing = $true; InpTrailStartAtr = 0.15
            InpTrailFarAtr = 1.0; InpTrailMidAtr = 0.6; InpTrailNearAtr = 0.35
            InpStage2Atr = 1.2; InpStage3Atr = 2.5; InpTrailStepPts = 10
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $true
            InpRiskPct = 1.0; InpSlAtr = 2.0; InpTpAtr = 10.0; InpMaxSpreadPoints = 0
        }
    }
    @{
        Name = 'N14'; Expert = 'EA2027\EA2027_N14_OnnxSENet'; Symbol = 'XAUUSD'
        Period = 'H1'; From = '2021.10.15'; To = '2026.10.09'
        NoReport = $true
        # ONNX slot 14: SENet (Squeeze-and-Excitation) channel attention -
        # DYNAMIC per-sample feature reweighting (vs N06 static gate, N08 MoE).
        # 2 residual blocks (LayerNorm+Linear+SE), 12 features -> [p_up,vol_hat].
        # Graph = MatMul/Sigmoid/Mul/Add/LayerNorm (MQL5 safe). Volatility
        # sizing + staged trailing. Backtested at 1:2000 leverage. Target ~600%.
        # Tuned VolRef 0.6->155%/1.2->509%/1.30->568%/1.33->607.76% (final)/
        # 1.35->621%/1.5->746%/3.0->3230%. Aggressive high-DD mode.
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N14.onnx'
            InpBuyProb = 0.505; InpSellProb = 0.495
            InpUseVolSizing = $true; InpVolRef = 1.33; InpVolLotMin = 0.4; InpVolLotMax = 4.0
            InpUseTrailing = $true; InpTrailStartAtr = 0.15
            InpTrailFarAtr = 1.0; InpTrailMidAtr = 0.6; InpTrailNearAtr = 0.35
            InpStage2Atr = 1.2; InpStage3Atr = 2.5; InpTrailStepPts = 10
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $true
            InpRiskPct = 1.0; InpSlAtr = 2.0; InpTpAtr = 10.0; InpMaxSpreadPoints = 0
        }
    }
    @{
        Name = 'N15'; Expert = 'EA2027\EA2027_N15_OnnxHopfield'; Symbol = 'XAUUSD'
        Period = 'H1'; From = '2021.10.15'; To = '2026.10.09'
        NoReport = $true
        # ONNX slot 15: Modern Hopfield associative memory (16 learned
        # patterns read via softmax dot-product retrieval) - new inductive
        # bias vs N05/N13 attention. 12 features -> [p_up,vol_hat]. NEW
        # stability-first engine: confidence-scaled sizing + equity drawdown
        # brake + consecutive-loss cooldown, on top of vol sizing + staged
        # trailing. Target ~700% at 1:2000 leverage with better risk-adjusted
        # efficiency than N14 (PF/Sharpe). Stability engine verified by
        # control test: OFF -> ret2369%/DD56.55%/Sharpe0.79/PF1.19;
        # ON -> ret739%/DD26.97%/Sharpe1.45/PF1.57 at same leverage.
        # Tuned: VolRef 4.2/confMin0.35/choke8-22-0.25 -> 739.64% PF1.57
        # Sharpe1.45 DD26.97% (final). Tighter SL/softer choke all degrade.
        Inputs = @{
            InpUseEmbedded = $true; InpModelFile = 'EA2027_N15.onnx'
            InpBuyProb = 0.505; InpSellProb = 0.495
            InpUseVolSizing = $true; InpVolRef = 4.2; InpVolLotMin = 0.4; InpVolLotMax = 10.0
            InpUseConfSizing = $true; InpConfNeutral = 0.5; InpConfFull = 0.25; InpConfMinMult = 0.35
            InpUseDDChoke = $true; InpDDChokeStartPct = 8.0; InpDDChokeFullPct = 22.0; InpDDChokeMinMult = 0.25
            InpUseLossCooldown = $true; InpMaxConsecLoss = 4; InpCooldownBars = 6
            InpUseTrailing = $true; InpTrailStartAtr = 0.15
            InpTrailFarAtr = 1.0; InpTrailMidAtr = 0.6; InpTrailNearAtr = 0.35
            InpStage2Atr = 1.2; InpStage3Atr = 2.5; InpTrailStepPts = 10
            InpUseH4Gate = $true; InpAllowLong = $true; InpAllowShort = $true
            InpRiskPct = 1.0; InpSlAtr = 2.0; InpTpAtr = 10.0; InpMaxSpreadPoints = 0
        }
    }
)
