/* Zero-DLL MT5 & MT4 Prop-Firm Calculator Engine (MIT License)
 * Pure client-side math module — zero dependencies, zero network calls.
 * UMD export: window.PropCalcEngine (browser) / module.exports (Node.js)
 */
(function (root, factory) {
  if (typeof module === "object" && module.exports) {
    module.exports = factory();
  } else {
    root.PropCalcEngine = factory();
  }
})(typeof globalThis !== "undefined" ? globalThis : this, function () {
  "use strict";

  var PROP_PRESETS = {
    ftmo_2step: {
      id: "ftmo_2step",
      label: "FTMO 2-Step (5% / 10%)",
      initialBalance: 100000,
      dailyAnchorMode: "MAX_BAL_EQ",
      dailyLossLimitPct: 5.0,
      maxDdMode: "STATIC",
      maxDdLimitPct: 10.0,
      profitTargetPct: 10.0,
      consistencyCapPct: 0,
      safetyBufferPct: 92,
      note: "Static 10% max loss from initial balance; 5% daily loss anchored on Max(day start balance, day start equity)."
    },
    ftmo_instant: {
      id: "ftmo_instant",
      label: "Instant Funding (3% / 10% Trail)",
      initialBalance: 100000,
      dailyAnchorMode: "MAX_BAL_EQ",
      dailyLossLimitPct: 3.0,
      maxDdMode: "TRAILING_EQ",
      maxDdLimitPct: 10.0,
      profitTargetPct: 10.0,
      consistencyCapPct: 30,
      safetyBufferPct: 90,
      note: "3% daily loss, 10% trailing high-water equity drawdown, and 30% best-day consistency cap."
    },
    trailing_eod: {
      id: "trailing_eod",
      label: "Trailing EOD (5% / 8% EOD)",
      initialBalance: 50000,
      dailyAnchorMode: "START_BAL",
      dailyLossLimitPct: 5.0,
      maxDdMode: "TRAILING_EOD",
      maxDdLimitPct: 8.0,
      profitTargetPct: 8.0,
      consistencyCapPct: 40,
      safetyBufferPct: 92,
      note: "Max drawdown trails end-of-day closed balance high-water mark (never intraday floating spikes)."
    },
    custom: {
      id: "custom",
      label: "Custom Rules",
      initialBalance: 100000,
      dailyAnchorMode: "MAX_BAL_EQ",
      dailyLossLimitPct: 4.0,
      maxDdMode: "STATIC",
      maxDdLimitPct: 8.0,
      profitTargetPct: 10.0,
      consistencyCapPct: 0,
      safetyBufferPct: 92,
      note: "Edit any field below to model your prop firm or personal risk desk parameters."
    }
  };

  var INSTRUMENT_PRESETS = {
    XAUUSD: {
      id: "XAUUSD",
      label: "XAUUSD",
      desc: "Gold Spot (100 oz)",
      contractSize: 100,
      digits: 2,
      point: 0.01,
      tickValuePerPoint: 1.0, // 100 oz * $0.01 = $1.00 / pt / lot
      entryPrice: 2680.00,
      slPoints: 850,
      rrMultiple: 2.0,
      leverage: 30,
      notionalPerLotUsd: 0, // 0 => entryPrice * contractSize
      commissionPerLot: 7.0,
      spreadPoints: 18,
      volMin: 0.01,
      volStep: 0.01,
      volMax: 100.0
    },
    US100_C1: {
      id: "US100_C1",
      label: "US100 (c=1)",
      desc: "Nasdaq CFD (Contract 1)",
      contractSize: 1,
      digits: 1,
      point: 0.1,
      tickValuePerPoint: 0.1, // 1 * $0.1 = $0.10 / pt / lot
      entryPrice: 21400.0,
      slPoints: 800,
      rrMultiple: 2.0,
      leverage: 20,
      notionalPerLotUsd: 0,
      commissionPerLot: 0.0,
      spreadPoints: 15,
      volMin: 0.01,
      volStep: 0.01,
      volMax: 500.0
    },
    USTEC_C20: {
      id: "USTEC_C20",
      label: "USTEC (c=20)",
      desc: "Nasdaq CFD (Contract 20)",
      contractSize: 20,
      digits: 1,
      point: 0.1,
      tickValuePerPoint: 2.0, // 20 * $0.1 = $2.00 / pt / lot
      entryPrice: 21400.0,
      slPoints: 800,
      rrMultiple: 2.0,
      leverage: 20,
      notionalPerLotUsd: 0,
      commissionPerLot: 0.0,
      spreadPoints: 15,
      volMin: 0.01,
      volStep: 0.01,
      volMax: 100.0
    },
    US30_C1: {
      id: "US30_C1",
      label: "US30 (c=1)",
      desc: "Dow Jones CFD (Contract 1)",
      contractSize: 1,
      digits: 1,
      point: 0.1,
      tickValuePerPoint: 0.1,
      entryPrice: 43200.0,
      slPoints: 1200,
      rrMultiple: 2.0,
      leverage: 20,
      notionalPerLotUsd: 0,
      commissionPerLot: 0.0,
      spreadPoints: 25,
      volMin: 0.01,
      volStep: 0.01,
      volMax: 500.0
    },
    GER40_C1: {
      id: "GER40_C1",
      label: "GER40 (c=1)",
      desc: "DAX CFD (Contract 1, USD equiv)",
      contractSize: 1,
      digits: 1,
      point: 0.1,
      tickValuePerPoint: 0.105, // ~EUR 0.10 * 1.05 EURUSD
      entryPrice: 20100.0,
      slPoints: 600,
      rrMultiple: 2.0,
      leverage: 20,
      notionalPerLotUsd: 21105.0,
      commissionPerLot: 0.0,
      spreadPoints: 14,
      volMin: 0.01,
      volStep: 0.01,
      volMax: 500.0
    },
    EURUSD: {
      id: "EURUSD",
      label: "EURUSD",
      desc: "FX Major (100k)",
      contractSize: 100000,
      digits: 5,
      point: 0.00001,
      tickValuePerPoint: 1.0, // $1 / pipette = $10 / pip
      entryPrice: 1.04500,
      slPoints: 200, // 20 pips
      rrMultiple: 2.0,
      leverage: 30,
      notionalPerLotUsd: 104500.0,
      commissionPerLot: 5.0,
      spreadPoints: 6,
      volMin: 0.01,
      volStep: 0.01,
      volMax: 100.0
    },
    GBPUSD: {
      id: "GBPUSD",
      label: "GBPUSD",
      desc: "FX Major (100k)",
      contractSize: 100000,
      digits: 5,
      point: 0.00001,
      tickValuePerPoint: 1.0,
      entryPrice: 1.25800,
      slPoints: 250,
      rrMultiple: 2.0,
      leverage: 30,
      notionalPerLotUsd: 125800.0,
      commissionPerLot: 5.0,
      spreadPoints: 8,
      volMin: 0.01,
      volStep: 0.01,
      volMax: 100.0
    },
    USDJPY: {
      id: "USDJPY",
      label: "USDJPY",
      desc: "FX Major (100k, USD approx)",
      contractSize: 100000,
      digits: 3,
      point: 0.001,
      tickValuePerPoint: 0.64, // 100 JPY / ~156.25
      entryPrice: 156.250,
      slPoints: 250,
      rrMultiple: 2.0,
      leverage: 30,
      notionalPerLotUsd: 100000.0,
      commissionPerLot: 5.0,
      spreadPoints: 9,
      volMin: 0.01,
      volStep: 0.01,
      volMax: 100.0
    },
    XAGUSD: {
      id: "XAGUSD",
      label: "XAGUSD",
      desc: "Silver Spot (5,000 oz)",
      contractSize: 5000,
      digits: 3,
      point: 0.001,
      tickValuePerPoint: 5.0, // 5000 oz * $0.001 = $5 / pt / lot
      entryPrice: 29.850,
      slPoints: 250,
      rrMultiple: 2.0,
      leverage: 20,
      notionalPerLotUsd: 0,
      commissionPerLot: 7.0,
      spreadPoints: 22,
      volMin: 0.01,
      volStep: 0.01,
      volMax: 50.0
    },
    BTCUSD: {
      id: "BTCUSD",
      label: "BTCUSD",
      desc: "Bitcoin CFD (1 BTC)",
      contractSize: 1,
      digits: 2,
      point: 0.01,
      tickValuePerPoint: 0.01, // 1 BTC * $0.01 = $0.01 / pt / lot
      entryPrice: 93500.00,
      slPoints: 150000, // $1,500 move
      rrMultiple: 2.0,
      leverage: 2,
      notionalPerLotUsd: 0,
      commissionPerLot: 0.0,
      spreadPoints: 2200,
      volMin: 0.01,
      volStep: 0.01,
      volMax: 50.0
    }
  };

  function sanitizeNum(val, fallback, min, max) {
    var n = Number(val);
    if (!Number.isFinite(n)) n = fallback;
    if (typeof min === "number" && n < min) n = min;
    if (typeof max === "number" && n > max) n = max;
    return n;
  }

  function stepDecimals(step) {
    if (!Number.isFinite(step) || step <= 0) return 2;
    var s = step.toString();
    if (s.indexOf("e-") >= 0) {
      return parseInt(s.split("e-")[1], 10) || 2;
    }
    var dot = s.indexOf(".");
    return dot >= 0 ? s.length - dot - 1 : 0;
  }

  function roundDec(v, d) {
    var p = Math.pow(10, d);
    return Math.round((v + Number.EPSILON) * p) / p;
  }

  function floorToStep(raw, step) {
    if (!Number.isFinite(raw) || raw <= 0 || !Number.isFinite(step) || step <= 0) return 0;
    var d = stepDecimals(step);
    var units = Math.floor((raw / step) + 1e-9);
    return roundDec(units * step, d);
  }

  function statusFromRatio(usedPct, breached) {
    if (breached || usedPct >= 100) return "BREACHED";
    if (usedPct >= 80) return "CRITICAL";
    if (usedPct >= 50) return "CAUTION";
    return "SAFE";
  }

  function computePropDrawdown(raw) {
    var p = raw || {};
    var initialBalance = sanitizeNum(p.initialBalance, 100000, 100, 100000000);
    var dayStartBalance = sanitizeNum(p.dayStartBalance, initialBalance, 0, 100000000);
    var dayStartEquity = sanitizeNum(p.dayStartEquity, dayStartBalance, 0, 100000000);
    var currentEquity = sanitizeNum(p.currentEquity, dayStartEquity, 0, 100000000);
    var highWaterEquity = sanitizeNum(p.highWaterEquity, Math.max(initialBalance, dayStartEquity, currentEquity), initialBalance, 100000000);
    var eodHighBalance = sanitizeNum(p.eodHighBalance, Math.max(initialBalance, dayStartBalance), initialBalance, 100000000);

    var dailyAnchorMode = (p.dailyAnchorMode === "START_BAL" || p.dailyAnchorMode === "START_EQ") ? p.dailyAnchorMode : "MAX_BAL_EQ";
    var maxDdMode = (p.maxDdMode === "TRAILING_EQ" || p.maxDdMode === "TRAILING_EOD") ? p.maxDdMode : "STATIC";

    var dailyLossLimitPct = sanitizeNum(p.dailyLossLimitPct, 5.0, 0.1, 50.0);
    var maxDdLimitPct = sanitizeNum(p.maxDdLimitPct, 10.0, 0.1, 90.0);
    var profitTargetPct = sanitizeNum(p.profitTargetPct, 10.0, 0, 500.0);
    var safetyBufferPct = sanitizeNum(p.safetyBufferPct, 92, 10, 100);
    var consistencyCapPct = sanitizeNum(p.consistencyCapPct, 0, 0, 100);

    var riskPerTradePct = sanitizeNum(p.riskPerTradePct, 0.5, 0.01, 20.0);
    var winRatePct = sanitizeNum(p.winRatePct, 50.0, 1, 99);
    var rewardToRisk = sanitizeNum(p.rewardToRisk, 1.8, 0.1, 20.0);
    var bestDayProfit = sanitizeNum(p.bestDayProfit, 0, 0, 100000000);
    var totalRealizedProfit = sanitizeNum(p.totalRealizedProfit, 0, -100000000, 100000000);

    // Daily Loss Anchor
    var dailyAnchor = dailyAnchorMode === "START_BAL"
      ? dayStartBalance
      : (dailyAnchorMode === "START_EQ" ? dayStartEquity : Math.max(dayStartBalance, dayStartEquity));
    var dailyLimitUsd = initialBalance * (dailyLossLimitPct / 100.0);
    var dailyFloor = dailyAnchor - dailyLimitUsd;
    var dailyUsedUsd = Math.max(0, dailyAnchor - currentEquity);
    var dailyRoomUsd = Math.max(0, currentEquity - dailyFloor);
    var dailySafeLimitUsd = dailyLimitUsd * (safetyBufferPct / 100.0);
    var dailySafeRoomUsd = Math.max(0, dailySafeLimitUsd - dailyUsedUsd);
    var dailyUsedPct = dailyLimitUsd > 0 ? (dailyUsedUsd / dailyLimitUsd) * 100.0 : 0;
    var dailyBreached = currentEquity <= dailyFloor;

    // Max Drawdown Anchor
    var maxAnchor = maxDdMode === "TRAILING_EQ"
      ? Math.max(initialBalance, highWaterEquity)
      : (maxDdMode === "TRAILING_EOD" ? Math.max(initialBalance, eodHighBalance) : initialBalance);
    var maxLimitUsd = initialBalance * (maxDdLimitPct / 100.0);
    var maxFloor = maxAnchor - maxLimitUsd;
    var maxUsedUsd = Math.max(0, maxAnchor - currentEquity);
    var maxRoomUsd = Math.max(0, currentEquity - maxFloor);
    var maxSafeLimitUsd = maxLimitUsd * (safetyBufferPct / 100.0);
    var maxSafeRoomUsd = Math.max(0, maxSafeLimitUsd - maxUsedUsd);
    var maxUsedPct = maxLimitUsd > 0 ? (maxUsedUsd / maxLimitUsd) * 100.0 : 0;
    var maxBreached = currentEquity <= maxFloor;

    // Binding constraint & survival math
    var bindingRoomUsd = Math.min(dailyRoomUsd, maxRoomUsd);
    var bindingSafeRoomUsd = Math.min(dailySafeRoomUsd, maxSafeRoomUsd);
    var bindingConstraint = dailySafeRoomUsd <= maxSafeRoomUsd ? "DAILY" : "MAX_DD";
    var riskUsdPerTrade = currentEquity * (riskPerTradePct / 100.0);
    var consecutiveLossesDaily = riskUsdPerTrade > 0 ? Math.floor(dailyRoomUsd / riskUsdPerTrade) : 0;
    var consecutiveLossesMax = riskUsdPerTrade > 0 ? Math.floor(maxRoomUsd / riskUsdPerTrade) : 0;
    var consecutiveLossesSafe = riskUsdPerTrade > 0 ? Math.floor(bindingSafeRoomUsd / riskUsdPerTrade) : 0;

    // Conservative max next-trade risk % (10% slippage cushion on safe buffer)
    var maxSafeNextRiskPct = currentEquity > 0
      ? Math.max(0, Math.min(10.0, ((bindingSafeRoomUsd * 0.90) / currentEquity) * 100.0))
      : 0;

    // Profit target
    var profitTargetUsd = initialBalance * (profitTargetPct / 100.0);
    var netProfitUsd = currentEquity - initialBalance;
    var profitProgressPct = profitTargetUsd > 0 ? Math.max(0, Math.min(100, (netProfitUsd / profitTargetUsd) * 100.0)) : 0;
    var profitRemainingUsd = Math.max(0, profitTargetUsd - netProfitUsd);

    // Consistency rule check
    var consistencyPct = (consistencyCapPct > 0 && totalRealizedProfit > 0)
      ? (bestDayProfit / totalRealizedProfit) * 100.0
      : 0;
    var consistencyStatus = consistencyCapPct <= 0
      ? "N/A"
      : (totalRealizedProfit <= 0 ? (bestDayProfit > 0 ? "EXCEEDED" : "N/A") : (consistencyPct <= consistencyCapPct ? "OK" : "EXCEEDED"));
    var requiredTotalProfitForConsistency = (consistencyCapPct > 0 && bestDayProfit > 0)
      ? bestDayProfit / (consistencyCapPct / 100.0)
      : 0;

    // Expectancy, Kelly & Streak Odds
    var pWin = winRatePct / 100.0;
    var pLoss = 1.0 - pWin;
    var expectancyR = (pWin * rewardToRisk) - pLoss;
    var fullKellyPct = Math.max(0, (pWin - (pLoss / rewardToRisk)) * 100.0);
    var halfKellyPct = fullKellyPct * 0.5;
    var streakDailyProbPct = consecutiveLossesDaily > 0 ? Math.pow(pLoss, consecutiveLossesDaily) * 100.0 : (dailyBreached ? 100.0 : 0);
    var streakSafeProbPct = consecutiveLossesSafe > 0 ? Math.pow(pLoss, consecutiveLossesSafe) * 100.0 : ((dailyBreached || maxBreached) ? 100.0 : 0);

    return {
      initialBalance: initialBalance,
      currentEquity: currentEquity,
      dailyAnchorMode: dailyAnchorMode,
      dailyAnchor: dailyAnchor,
      dailyLimitUsd: dailyLimitUsd,
      dailyFloor: dailyFloor,
      dailyUsedUsd: dailyUsedUsd,
      dailyUsedPct: dailyUsedPct,
      dailyRoomUsd: dailyRoomUsd,
      dailySafeRoomUsd: dailySafeRoomUsd,
      dailyBreached: dailyBreached,
      dailyStatus: statusFromRatio(dailyUsedPct, dailyBreached),

      maxDdMode: maxDdMode,
      maxAnchor: maxAnchor,
      maxLimitUsd: maxLimitUsd,
      maxFloor: maxFloor,
      maxUsedUsd: maxUsedUsd,
      maxUsedPct: maxUsedPct,
      maxRoomUsd: maxRoomUsd,
      maxSafeRoomUsd: maxSafeRoomUsd,
      maxBreached: maxBreached,
      maxStatus: statusFromRatio(maxUsedPct, maxBreached),

      bindingRoomUsd: bindingRoomUsd,
      bindingSafeRoomUsd: bindingSafeRoomUsd,
      bindingConstraint: bindingConstraint,
      riskUsdPerTrade: riskUsdPerTrade,
      consecutiveLossesDaily: consecutiveLossesDaily,
      consecutiveLossesMax: consecutiveLossesMax,
      consecutiveLossesSafe: consecutiveLossesSafe,
      maxSafeNextRiskPct: maxSafeNextRiskPct,

      profitTargetUsd: profitTargetUsd,
      netProfitUsd: netProfitUsd,
      profitProgressPct: profitProgressPct,
      profitRemainingUsd: profitRemainingUsd,

      consistencyCapPct: consistencyCapPct,
      consistencyPct: consistencyPct,
      consistencyStatus: consistencyStatus,
      requiredTotalProfitForConsistency: requiredTotalProfitForConsistency,

      expectancyR: expectancyR,
      fullKellyPct: fullKellyPct,
      halfKellyPct: halfKellyPct,
      streakDailyProbPct: streakDailyProbPct,
      streakSafeProbPct: streakSafeProbPct
    };
  }

  function splitLotsMicroSafe(totalLots, splitCount, volMin, volStep) {
    var vmin = sanitizeNum(volMin, 0.01, 0.0001, 100);
    var vstep = sanitizeNum(volStep, 0.01, 0.0001, 100);
    var dec = stepDecimals(vstep);
    var total = roundDec(Math.max(0, sanitizeNum(totalLots, 0, 0, 100000)), dec);
    var sc = Math.max(1, Math.min(3, Math.round(sanitizeNum(splitCount, 1, 1, 3))));

    if (total < vmin - 1e-9) return [];

    // Reduce number of legs gracefully when lot size cannot cover splitCount * volMin
    while (sc > 1 && total + 1e-9 < sc * vmin) {
      sc -= 1;
    }
    if (sc === 1) return [total];

    var weights = sc === 2 ? [0.5, 0.5] : [0.4, 0.3, 0.3];
    var legs = [];
    var assigned = 0;
    for (var i = 0; i < sc - 1; i++) {
      var leg = floorToStep(total * weights[i], vstep);
      if (leg < vmin) leg = vmin;
      legs.push(roundDec(leg, dec));
      assigned = roundDec(assigned + leg, dec);
    }
    var rem = roundDec(total - assigned, dec);
    if (rem < vmin - 1e-9) {
      // Shift one step back from largest earlier leg until rem >= vmin
      for (var j = 0; j < legs.length && rem < vmin - 1e-9; j++) {
        while (legs[j] - vstep >= vmin - 1e-9 && rem < vmin - 1e-9) {
          legs[j] = roundDec(legs[j] - vstep, dec);
          rem = roundDec(rem + vstep, dec);
        }
      }
    }
    legs.push(roundDec(Math.max(0, rem), dec));
    return legs;
  }

  function computeMt5PositionSize(raw) {
    var p = raw || {};
    var accountBalance = sanitizeNum(p.accountBalance, 100000, 10, 100000000);
    var riskMode = p.riskMode === "FIXED_USD" ? "FIXED_USD" : "PCT";
    var riskValue = sanitizeNum(p.riskValue, riskMode === "PCT" ? 1.0 : 500, 0.01, 10000000);
    var direction = p.direction === "SELL" ? "SELL" : "BUY";

    var entryPrice = sanitizeNum(p.entryPrice, 2680.0, 0.00001, 10000000);
    var contractSize = sanitizeNum(p.contractSize, 100, 0.001, 10000000);
    var digits = Math.max(0, Math.min(6, Math.round(sanitizeNum(p.digits, 2, 0, 6))));
    var point = sanitizeNum(p.point, 0.01, 0.0000001, 100);
    var tickValuePerPoint = sanitizeNum(p.tickValuePerPoint, 1.0, 0.000001, 100000);
    var slPoints = sanitizeNum(p.slPoints, 850, 1, 10000000);
    var rrMultiple = sanitizeNum(p.rrMultiple, 2.0, 0.1, 50.0);
    var leverage = sanitizeNum(p.leverage, 30, 1, 2000);
    var notionalOverride = sanitizeNum(p.notionalPerLotUsd, 0, 0, 100000000);
    var marginCapPct = sanitizeNum(p.marginCapPct, 95, 5, 100);
    var commissionPerLot = sanitizeNum(p.commissionPerLot, 7.0, 0, 500);
    var spreadPoints = sanitizeNum(p.spreadPoints, 18, 0, 100000);
    var openRiskPct = sanitizeNum(p.openRiskPct, 0, 0, 100);
    var maxPortfolioRiskPct = sanitizeNum(p.maxPortfolioRiskPct, 4.0, 0, 100);
    var splitCount = Math.max(1, Math.min(3, Math.round(sanitizeNum(p.splitCount, 1, 1, 3))));
    var volMin = sanitizeNum(p.volMin, 0.01, 0.0001, 100);
    var volStep = sanitizeNum(p.volStep, 0.01, 0.0001, 100);
    var volMax = sanitizeNum(p.volMax, 100.0, volMin, 100000);
    var volDec = stepDecimals(volStep);

    var riskBudgetUsd = riskMode === "FIXED_USD" ? riskValue : accountBalance * (riskValue / 100.0);
    var lossPerLotExComm = slPoints * tickValuePerPoint;
    var lossPerLotIncComm = lossPerLotExComm + commissionPerLot;

    var rawLots = lossPerLotIncComm > 0 ? riskBudgetUsd / lossPerLotIncComm : 0;
    var quantizedLots = Math.min(volMax, floorToStep(rawLots, volStep));

    var notionalPerLot = notionalOverride > 0 ? notionalOverride : (entryPrice * contractSize);
    var marginPerLot = leverage > 0 ? notionalPerLot / leverage : 0;
    var marginCapUsd = accountBalance * (marginCapPct / 100.0);
    var marginCapLots = marginPerLot > 0 ? Math.min(volMax, floorToStep(marginCapUsd / marginPerLot, volStep)) : volMax;

    var marginCapped = marginPerLot > 0 && quantizedLots > marginCapLots;
    var finalLots = marginCapped ? marginCapLots : quantizedLots;
    var belowMinLot = finalLots < volMin - 1e-9;
    if (belowMinLot) finalLots = 0;

    var commissionUsd = finalLots * commissionPerLot;
    var actualRiskUsd = finalLots * lossPerLotIncComm;
    var actualRiskPct = accountBalance > 0 ? (actualRiskUsd / accountBalance) * 100.0 : 0;
    var marginReqUsd = finalLots * marginPerLot;
    var marginUsedPct = accountBalance > 0 ? (marginReqUsd / accountBalance) * 100.0 : 0;

    var tpPoints = slPoints * rrMultiple;
    var sign = direction === "BUY" ? 1 : -1;
    var slPrice = roundDec(entryPrice - sign * slPoints * point, digits);
    var tpPrice = roundDec(entryPrice + sign * tpPoints * point, digits);

    var grossRewardUsd = finalLots * tpPoints * tickValuePerPoint;
    var netRewardUsd = Math.max(0, grossRewardUsd - commissionUsd);
    var netRr = actualRiskUsd > 0 ? netRewardUsd / actualRiskUsd : 0;

    var spreadPctOfSl = slPoints > 0 ? (spreadPoints / slPoints) * 100.0 : 0;
    var spreadWarning = spreadPctOfSl > 15.0;

    var portfolioRiskAfterPct = openRiskPct + actualRiskPct;
    var portfolioCapBreached = maxPortfolioRiskPct > 0 && portfolioRiskAfterPct > maxPortfolioRiskPct + 1e-9;

    // Multi-TP split legs (proportional targets: 1 TP=[1.0R*mult], 2 TP=[0.5,1.0], 3 TP=[0.45,0.72,1.0])
    var legs = splitLotsMicroSafe(finalLots, splitCount, volMin, volStep);
    var legFractions = legs.length === 1 ? [1.0] : (legs.length === 2 ? [0.5, 1.0] : [0.45, 0.72, 1.0]);
    var tpSplits = [];
    var blendedNetReward = 0;
    for (var i = 0; i < legs.length; i++) {
      var lt = legs[i];
      var frac = legFractions[i];
      var legPts = tpPoints * frac;
      var legPrice = roundDec(entryPrice + sign * legPts * point, digits);
      var legGross = lt * legPts * tickValuePerPoint;
      var legComm = lt * commissionPerLot;
      var legNet = legGross - legComm;
      blendedNetReward += legNet;
      tpSplits.push({
        leg: i + 1,
        label: "TP" + (i + 1),
        lots: lt,
        pctOfTotal: finalLots > 0 ? (lt / finalLots) * 100.0 : 0,
        targetPrice: legPrice,
        distancePts: Math.round(legPts),
        rMultiple: rrMultiple * frac,
        netRewardUsd: legNet
      });
    }

    return {
      direction: direction,
      accountBalance: accountBalance,
      riskBudgetUsd: riskBudgetUsd,
      lossPerLotExComm: lossPerLotExComm,
      lossPerLotIncComm: lossPerLotIncComm,
      rawLots: rawLots,
      quantizedLots: quantizedLots,
      marginPerLot: marginPerLot,
      marginCapUsd: marginCapUsd,
      marginCapLots: marginCapLots,
      marginCapped: marginCapped,
      belowMinLot: belowMinLot,
      finalLots: finalLots,
      volDigits: volDec,
      marginReqUsd: marginReqUsd,
      marginUsedPct: marginUsedPct,
      commissionUsd: commissionUsd,
      actualRiskUsd: actualRiskUsd,
      actualRiskPct: actualRiskPct,
      slPrice: slPrice,
      tpPrice: tpPrice,
      tpPoints: tpPoints,
      grossRewardUsd: grossRewardUsd,
      netRewardUsd: netRewardUsd,
      netRr: netRr,
      spreadPctOfSl: spreadPctOfSl,
      spreadWarning: spreadWarning,
      portfolioRiskAfterPct: portfolioRiskAfterPct,
      portfolioCapBreached: portfolioCapBreached,
      tpSplits: tpSplits,
      blendedNetReward: blendedNetReward
    };
  }

  function computeCopierNormalization(raw) {
    var p = raw || {};
    var sizingMode = (p.sizingMode === "EQUITY_RATIO" || p.sizingMode === "LOT_MULT") ? p.sizingMode : "RISK_MATCH_SL";
    var masterEquity = sanitizeNum(p.masterEquity, 100000, 10, 100000000);
    var slaveEquity = sanitizeNum(p.slaveEquity, 50000, 10, 100000000);
    var masterLots = sanitizeNum(p.masterLots, 1.0, 0.01, 10000);
    var masterContract = sanitizeNum(p.masterContractSize, 1, 0.001, 10000000);
    var slaveContract = sanitizeNum(p.slaveContractSize, 20, 0.001, 10000000);
    var riskScale = sanitizeNum(p.riskScale, 1.0, 0.01, 100.0);
    var slPoints = sanitizeNum(p.slPoints, 800, 1, 10000000);
    var masterPoint = sanitizeNum(p.masterPoint, 0.1, 0.0000001, 100);
    var slavePoint = sanitizeNum(p.slavePoint, 0.1, 0.0000001, 100);
    var volMin = sanitizeNum(p.volMin, 0.01, 0.0001, 100);
    var volStep = sanitizeNum(p.volStep, 0.01, 0.0001, 100);
    var volDec = stepDecimals(volStep);

    var contractRatio = slaveContract > 0 ? (masterContract / slaveContract) : 1.0;
    var equityRatio = masterEquity > 0 ? (slaveEquity / masterEquity) : 1.0;

    var masterRiskUsd = masterLots * slPoints * masterContract * masterPoint;
    var masterRiskPct = masterEquity > 0 ? (masterRiskUsd / masterEquity) * 100.0 : 0;

    var rawSlaveLots = 0;
    if (sizingMode === "LOT_MULT") {
      rawSlaveLots = masterLots * riskScale * contractRatio;
    } else {
      // RISK_MATCH_SL and EQUITY_RATIO match equity-scaled dollar exposure normalized across contracts & point sizes
      var pointRatio = slavePoint > 0 ? (masterPoint / slavePoint) : 1.0;
      rawSlaveLots = masterLots * equityRatio * contractRatio * pointRatio * riskScale;
    }

    var slaveLots = floorToStep(rawSlaveLots, volStep);
    var clampedMin = false;
    var skippedMin = false;
    if (slaveLots < volMin - 1e-9) {
      if (p.minLotPolicy === "CLAMP") {
        slaveLots = volMin;
        clampedMin = true;
      } else {
        slaveLots = 0;
        skippedMin = true;
      }
    }

    var slaveRiskUsd = slaveLots * slPoints * slaveContract * slavePoint;
    var slaveRiskPct = slaveEquity > 0 ? (slaveRiskUsd / slaveEquity) * 100.0 : 0;

    // Naive un-normalized warning (what happens with a dumb copier!)
    var naiveLots = floorToStep(masterLots * equityRatio * riskScale, volStep);
    var naiveRiskUsd = naiveLots * slPoints * slaveContract * slavePoint;
    var naiveRiskPct = slaveEquity > 0 ? (naiveRiskUsd / slaveEquity) * 100.0 : 0;

    return {
      sizingMode: sizingMode,
      contractRatio: contractRatio,
      equityRatio: equityRatio,
      masterRiskUsd: masterRiskUsd,
      masterRiskPct: masterRiskPct,
      rawSlaveLots: rawSlaveLots,
      slaveLots: slaveLots,
      volDigits: volDec,
      clampedMin: clampedMin,
      skippedMin: skippedMin,
      slaveRiskUsd: slaveRiskUsd,
      slaveRiskPct: slaveRiskPct,
      naiveLots: naiveLots,
      naiveRiskPct: naiveRiskPct,
      naiveMultiplier: masterRiskPct > 0 ? (naiveRiskPct / masterRiskPct) : 1.0
    };
  }

  return {
    PROP_PRESETS: PROP_PRESETS,
    INSTRUMENT_PRESETS: INSTRUMENT_PRESETS,
    sanitizeNum: sanitizeNum,
    floorToStep: floorToStep,
    splitLotsMicroSafe: splitLotsMicroSafe,
    computePropDrawdown: computePropDrawdown,
    computeMt5PositionSize: computeMt5PositionSize,
    computeCopierNormalization: computeCopierNormalization
  };
});
