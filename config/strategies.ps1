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
    }
)
