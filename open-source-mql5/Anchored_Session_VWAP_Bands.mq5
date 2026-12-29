//+------------------------------------------------------------------+
//|                                  Anchored_Session_VWAP_Bands.mq5 |
//|                                        Copyright Aminou Tcha Abi |
//|                     https://www.mql5.com/en/users/electron3068   |
//+------------------------------------------------------------------+
#ifndef VWAP_UNIT_TEST
#property copyright   "Copyright Aminou Tcha Abi"
#property link        "https://www.mql5.com/en/users/electron3068"
#property version     "1.00"
#property description "Anchored Session VWAP with exact volume-weighted Standard Deviation Bands (+/-1s, +/-2s)."
#property description "Supports Daily UTC, Weekly, London Open & New York Open anchors, auto UTC offset,"
#property description "auto Dark/Light palette, compact sigma distance readout & 5 non-repainting iCustom buffers."
#property indicator_chart_window
#property indicator_buffers 5
#property indicator_plots   5

#property indicator_label1  "VWAP"
#property indicator_type1   DRAW_LINE
#property indicator_color1  C'251,191,36'
#property indicator_style1  STYLE_SOLID
#property indicator_width1  2

#property indicator_label2  "+1 Sigma"
#property indicator_type2   DRAW_LINE
#property indicator_color2  C'56,189,248'
#property indicator_style2  STYLE_DASH
#property indicator_width2  1

#property indicator_label3  "-1 Sigma"
#property indicator_type3   DRAW_LINE
#property indicator_color3  C'56,189,248'
#property indicator_style3  STYLE_DASH
#property indicator_width3  1

#property indicator_label4  "+2 Sigma"
#property indicator_type4   DRAW_LINE
#property indicator_color4  C'248,113,113'
#property indicator_style4  STYLE_DOT
#property indicator_width4  1

#property indicator_label5  "-2 Sigma"
#property indicator_type5   DRAW_LINE
#property indicator_color5  C'52,211,153'
#property indicator_style5  STYLE_DOT
#property indicator_width5  1
#endif

//--- Enumerations
enum ENUM_VWAP_ANCHOR
  {
   VWAP_DAILY_UTC   = 0, // Daily Reset (Custom UTC Hour)
   VWAP_WEEKLY      = 1, // Weekly (Monday 00:00 UTC)
   VWAP_LONDON_OPEN = 2, // London Open (07:00 UTC)
   VWAP_NY_OPEN     = 3  // New York Open (12:00 UTC)
  };

enum ENUM_VWAP_PRICE
  {
   VWAP_PRICE_TYPICAL  = 0, // Typical (H + L + C) / 3
   VWAP_PRICE_WEIGHTED = 1, // Weighted (H + L + 2C) / 4
   VWAP_PRICE_CLOSE    = 2  // Close
  };

enum ENUM_VWAP_VOL
  {
   VWAP_VOL_AUTO = 0, // Auto (Real if > 0, else Tick)
   VWAP_VOL_TICK = 1, // Tick Volume
   VWAP_VOL_REAL = 2  // Real Volume
  };

enum ENUM_VWAP_THEME
  {
   VWAP_THEME_AUTO  = 0, // Auto-Detect Chart Dark/Light
   VWAP_THEME_DARK  = 1, // Obsidian Dark
   VWAP_THEME_LIGHT = 2  // Clean Light
  };

enum ENUM_VWAP_CORNER
  {
   VWAP_TOP_LEFT     = 0, // Top Left
   VWAP_TOP_RIGHT    = 1, // Top Right
   VWAP_BOTTOM_LEFT  = 2, // Bottom Left
   VWAP_BOTTOM_RIGHT = 3  // Bottom Right
  };

//--- Inputs
input group "=== 1. Anchor & Session Alignment ==="
input ENUM_VWAP_ANCHOR InpAnchorMode      = VWAP_DAILY_UTC;     // Anchor reset mode
input int              InpDailyResetUtc   = 0;                  // Daily reset hour (UTC 0..23)
input bool             InpAutoUtcOffset   = true;               // Auto-detect broker UTC offset
input int              InpManualUtcOffset = 0;                  // Manual broker-UTC offset (hrs)

input group "=== 2. Calculation & Sigma Bands ==="
input ENUM_VWAP_PRICE  InpPriceSource     = VWAP_PRICE_TYPICAL; // Price source
input ENUM_VWAP_VOL    InpVolumeMode      = VWAP_VOL_AUTO;      // Volume weighting mode
input double           InpBand1Mult       = 1.0;                // Inner band multiplier (sigma)
input double           InpBand2Mult       = 2.0;                // Outer band multiplier (sigma)
input bool             InpShowBand1       = true;               // Show +/-1 sigma bands
input bool             InpShowBand2       = true;               // Show +/-2 sigma bands

input group "=== 3. Compact Status Badge & Theme ==="
input bool             InpShowBadge       = true;               // Show live VWAP / sigma badge
input ENUM_VWAP_THEME  InpTheme           = VWAP_THEME_AUTO;    // Color palette mode
input ENUM_VWAP_CORNER InpBadgeCorner     = VWAP_TOP_RIGHT;     // Badge corner anchor
input int              InpBadgeX          = 14;                 // Badge horizontal margin (px)
input int              InpBadgeY          = 20;                 // Badge vertical margin (px)

//--- Constants
#define SVWAP_PFX     "SVWAP_"
#define SVWAP_BADGE_W 236
#define SVWAP_BADGE_H 68

//--- Indicator Buffers
double BufVwap[];
double BufUp1[];
double BufDn1[];
double BufUp2[];
double BufDn2[];

//--- Runtime State
bool   g_darkTheme     = true;
bool   g_badgeBuilt    = false;
int    g_brokerOffsetS = 0;
double g_lastVwap      = 0.0;
double g_lastSigma     = 0.0;
double g_lastZScore    = 0.0;
ulong  g_lastThemeMs   = 0;

//+------------------------------------------------------------------+
//| Pure Calculation Helpers (directly tested via VWAP_UNIT_TEST)    |
//+------------------------------------------------------------------+
int ComputeBrokerUtcOffsetSec(const datetime serverTime,
                              const datetime gmtTime,
                              const bool useAuto,
                              const int manualHours)
  {
   if(!useAuto)
      return manualHours * 3600;
   long raw = (long)serverTime - (long)gmtTime;
   // Guard disconnected / Strategy Tester anomalies beyond +/-14 hours
   if(raw < -50400 || raw > 50400)
      return manualHours * 3600;
   // Round to nearest 15 minutes (900 seconds)
   long rounded = (long)MathRound((double)raw / 900.0) * 900;
   return (int)rounded;
  }

long ComputeAnchorSessionKey(const datetime utcTime,
                             const ENUM_VWAP_ANCHOR mode,
                             const int dailyResetUtc)
  {
   if(mode == VWAP_WEEKLY)
     {
      MqlDateTime dt;
      TimeToStruct(utcTime, dt);
      int monOffset = (dt.day_of_week == 0) ? 6 : (dt.day_of_week - 1);
      dt.hour = 0;
      dt.min  = 0;
      dt.sec  = 0;
      datetime dayStart = StructToTime(dt);
      datetime monday   = dayStart - (datetime)(monOffset * 86400);
      return (long)monday / 86400;
     }

   int shiftHours = 0;
   if(mode == VWAP_DAILY_UTC)
      shiftHours = MathMax(0, MathMin(23, dailyResetUtc));
   else
      if(mode == VWAP_LONDON_OPEN)
         shiftHours = 7;
      else
         shiftHours = 12; // VWAP_NY_OPEN

   long shifted = (long)utcTime - (long)(shiftHours * 3600);
   if(shifted < 0)
      return 0;
   return shifted / 86400;
  }

double ComputeBarPrice(const ENUM_VWAP_PRICE mode,
                       const double high,
                       const double low,
                       const double close)
  {
   if(mode == VWAP_PRICE_WEIGHTED)
      return (high + low + 2.0 * close) * 0.25;
   if(mode == VWAP_PRICE_CLOSE)
      return close;
   return (high + low + close) / 3.0;
  }

double ResolveBarVolume(const ENUM_VWAP_VOL mode,
                        const long tickVol,
                        const long realVol)
  {
   long chosen = 0;
   if(mode == VWAP_VOL_REAL)
      chosen = realVol;
   else
      if(mode == VWAP_VOL_TICK)
         chosen = tickVol;
      else
         chosen = (realVol > 0) ? realVol : tickVol;

   // Never return zero or negative volume to avoid NaN / division by zero
   return (chosen > 0) ? (double)chosen : 1.0;
  }

//--- Compute exact volume-weighted mean and std dev using a reference price shift
//--- (prevents catastrophic floating-point cancellation on high-price assets like BTCUSD / US30)
void ComputeVwapAndSigma(const double sumV,
                         const double sumVd,
                         const double sumVd2,
                         double &outVwap,
                         double &outSigma,
                         const double refPrice = 0.0)
  {
   if(sumV <= 0.0)
     {
      outVwap  = 0.0;
      outSigma = 0.0;
      return;
     }
   double meanD    = sumVd / sumV;
   double meanSqD  = sumVd2 / sumV;
   double variance = MathMax(0.0, meanSqD - meanD * meanD);
   outVwap  = refPrice + meanD;
   outSigma = MathSqrt(variance);
  }

double ComputeSigmaZScore(const double price,
                          const double vwap,
                          const double sigma)
  {
   if(sigma <= 1e-12)
      return 0.0;
   return (price - vwap) / sigma;
  }

ENUM_BASE_CORNER BaseCornerFromVwap(const ENUM_VWAP_CORNER c)
  {
   if(c == VWAP_TOP_RIGHT)
      return CORNER_RIGHT_UPPER;
   if(c == VWAP_BOTTOM_LEFT)
      return CORNER_LEFT_LOWER;
   if(c == VWAP_BOTTOM_RIGHT)
      return CORNER_RIGHT_LOWER;
   return CORNER_LEFT_UPPER;
  }

//--- Seed cumulative sums for live incremental bars so they match full recalculation bit-for-bit
void SeedVwapAccumulator(const int startIdx,
                         const datetime &time[],
                         const double &high[],
                         const double &low[],
                         const double &close[],
                         const long &tickVol[],
                         const long &realVol[],
                         const int brokerOffsetS,
                         const ENUM_VWAP_ANCHOR anchorMode,
                         const int dailyResetUtc,
                         const ENUM_VWAP_PRICE priceMode,
                         const ENUM_VWAP_VOL volMode,
                         long &outKey,
                         double &outRefPrice,
                         double &outSumV,
                         double &outSumVd,
                         double &outSumVd2)
  {
   outKey      = -1;
   outRefPrice = 0.0;
   outSumV     = 0.0;
   outSumVd    = 0.0;
   outSumVd2   = 0.0;
   if(startIdx <= 0)
      return;

   int idx = startIdx - 1;
   long targetKey = ComputeAnchorSessionKey(time[idx] - brokerOffsetS, anchorMode, dailyResetUtc);
   int minIdx = MathMax(0, startIdx - 2000);
   int firstIdx = idx;
   // Locate earliest bar of the same anchor session
   for(int k = idx - 1; k >= minIdx; k--)
     {
      long mk = ComputeAnchorSessionKey(time[k] - brokerOffsetS, anchorMode, dailyResetUtc);
      if(mk != targetKey)
         break;
      firstIdx = k;
     }

   // Accumulate forward from session start shifted by first bar's price (zero cancellation error)
   double refPrice = ComputeBarPrice(priceMode, high[firstIdx], low[firstIdx], close[firstIdx]);
   double sumV = 0.0, sumVd = 0.0, sumVd2 = 0.0;
   for(int k = firstIdx; k <= idx; k++)
     {
      double tp = ComputeBarPrice(priceMode, high[k], low[k], close[k]);
      double d  = tp - refPrice;
      double v  = ResolveBarVolume(volMode, tickVol[k], realVol[k]);
      sumV   += v;
      sumVd  += v * d;
      sumVd2 += v * d * d;
     }
   outKey      = targetKey;
   outRefPrice = refPrice;
   outSumV     = sumV;
   outSumVd    = sumVd;
   outSumVd2   = sumVd2;
  }

//+------------------------------------------------------------------+
//| Theme & Badge Helpers                                            |
//+------------------------------------------------------------------+
bool IsChartBgLight()
  {
   long bg = ChartGetInteger(0, CHART_COLOR_BACKGROUND, 0);
   int r = (int)(bg & 0xFF);
   int g = (int)((bg >> 8) & 0xFF);
   int b = (int)((bg >> 16) & 0xFF);
   return ((0.299 * r + 0.587 * g + 0.114 * b) > 140.0);
  }

string AnchorLabelText()
  {
   if(InpAnchorMode == VWAP_WEEKLY)
      return "Weekly (Mon 00 UTC)";
   if(InpAnchorMode == VWAP_LONDON_OPEN)
      return "London (07 UTC)";
   if(InpAnchorMode == VWAP_NY_OPEN)
      return "New York (12 UTC)";
   return StringFormat("Daily (%02d UTC)", MathMax(0, MathMin(23, InpDailyResetUtc)));
  }

void DeleteVwapObjects()
  {
   int total = ObjectsTotal(0, 0, -1);
   for(int i = total - 1; i >= 0; i--)
     {
      string nm = ObjectName(0, i, 0, -1);
      if(StringFind(nm, SVWAP_PFX) == 0)
         ObjectDelete(0, nm);
     }
  }

void ApplyPlotThemeColors()
  {
   color cVwap = g_darkTheme ? C'251,191,36' : C'217,119,6';
   color cS1   = g_darkTheme ? C'56,189,248' : C'2,132,199';
   color cUp2  = g_darkTheme ? C'248,113,113' : C'220,38,38';
   color cDn2  = g_darkTheme ? C'52,211,153' : C'5,150,105';

   PlotIndexSetInteger(0, PLOT_LINE_COLOR, cVwap);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, cS1);
   PlotIndexSetInteger(2, PLOT_LINE_COLOR, cS1);
   PlotIndexSetInteger(3, PLOT_LINE_COLOR, cUp2);
   PlotIndexSetInteger(4, PLOT_LINE_COLOR, cDn2);

   PlotIndexSetInteger(1, PLOT_DRAW_TYPE, InpShowBand1 ? DRAW_LINE : DRAW_NONE);
   PlotIndexSetInteger(2, PLOT_DRAW_TYPE, InpShowBand1 ? DRAW_LINE : DRAW_NONE);
   PlotIndexSetInteger(3, PLOT_DRAW_TYPE, InpShowBand2 ? DRAW_LINE : DRAW_NONE);
   PlotIndexSetInteger(4, PLOT_DRAW_TYPE, InpShowBand2 ? DRAW_LINE : DRAW_NONE);
  }

void BuildBadge()
  {
   DeleteVwapObjects();
   if(!InpShowBadge)
     {
      g_badgeBuilt = false;
      return;
     }

   ENUM_BASE_CORNER corner = BaseCornerFromVwap(InpBadgeCorner);
   bool rightEdge = (InpBadgeCorner == VWAP_TOP_RIGHT || InpBadgeCorner == VWAP_BOTTOM_RIGHT);
   bool botEdge   = (InpBadgeCorner == VWAP_BOTTOM_LEFT || InpBadgeCorner == VWAP_BOTTOM_RIGHT);
   int rectX = rightEdge ? (InpBadgeX + SVWAP_BADGE_W) : InpBadgeX;
   int rectY = botEdge   ? (InpBadgeY + SVWAP_BADGE_H) : InpBadgeY;
   int padX  = rightEdge ? (rectX - 10) : (InpBadgeX + 10);
   int topY  = botEdge   ? (InpBadgeY + SVWAP_BADGE_H - 7) : (InpBadgeY + 7);
   int dir   = botEdge   ? -1 : 1;

   color cBg  = g_darkTheme ? C'11,16,28'    : C'248,250,252';
   color cHdr = g_darkTheme ? C'20,28,45'    : C'241,245,249';
   color cBrd = g_darkTheme ? C'40,54,82'    : C'203,213,225';
   color cTxt = g_darkTheme ? C'241,245,249' : C'15,23,42';
   color cMut = g_darkTheme ? C'148,163,184' : C'71,85,105';
   color cAcc = g_darkTheme ? C'251,191,36'  : C'217,119,6';

   // Background card
   string nmBg = SVWAP_PFX + "BG";
   ObjectCreate(0, nmBg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, nmBg, OBJPROP_CORNER, corner);
   ObjectSetInteger(0, nmBg, OBJPROP_XDISTANCE, rectX);
   ObjectSetInteger(0, nmBg, OBJPROP_YDISTANCE, rectY);
   ObjectSetInteger(0, nmBg, OBJPROP_XSIZE, SVWAP_BADGE_W);
   ObjectSetInteger(0, nmBg, OBJPROP_YSIZE, SVWAP_BADGE_H);
   ObjectSetInteger(0, nmBg, OBJPROP_BGCOLOR, cBg);
   ObjectSetInteger(0, nmBg, OBJPROP_COLOR, cBrd);
   ObjectSetInteger(0, nmBg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, nmBg, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nmBg, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, nmBg, OBJPROP_BACK, false);

   // Header bar
   string nmHdr = SVWAP_PFX + "HDR";
   ObjectCreate(0, nmHdr, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, nmHdr, OBJPROP_CORNER, corner);
   ObjectSetInteger(0, nmHdr, OBJPROP_XDISTANCE, rectX);
   ObjectSetInteger(0, nmHdr, OBJPROP_YDISTANCE, rectY);
   ObjectSetInteger(0, nmHdr, OBJPROP_XSIZE, SVWAP_BADGE_W);
   ObjectSetInteger(0, nmHdr, OBJPROP_YSIZE, 22);
   ObjectSetInteger(0, nmHdr, OBJPROP_BGCOLOR, cHdr);
   ObjectSetInteger(0, nmHdr, OBJPROP_COLOR, cBrd);
   ObjectSetInteger(0, nmHdr, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, nmHdr, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nmHdr, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, nmHdr, OBJPROP_BACK, false);

   string lblNames[3] = {"TITLE", "VAL", "INFO"};
   string lblTxts[3]  = {"ANCHORED SESSION VWAP", "VWAP: --  |  Z: --", "Anchor: --"};
   int    lblOffs[3]  = {0, 21, 40};
   int    lblSizes[3] = {8, 8, 7};
   bool   lblBolds[3] = {true, true, false};
   color  lblClrs[3]  = {cTxt, cAcc, cMut};

   for(int i = 0; i < 3; i++)
     {
      string nm = SVWAP_PFX + lblNames[i];
      ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, corner);
      ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, padX);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, topY + dir * lblOffs[i]);
      ObjectSetString(0, nm, OBJPROP_TEXT, lblTxts[i]);
      ObjectSetString(0, nm, OBJPROP_FONT, lblBolds[i] ? "Segoe UI Bold" : "Segoe UI");
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, lblSizes[i]);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, lblClrs[i]);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, nm, OBJPROP_BACK, false);
     }
   g_badgeBuilt = true;
  }

void UpdateBadge()
  {
   if(!InpShowBadge)
      return;
   if(!g_badgeBuilt)
      BuildBadge();

   int digs = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   color zClr = g_darkTheme ? C'251,191,36' : C'217,119,6';
   if(MathAbs(g_lastZScore) >= InpBand2Mult)
      zClr = (g_lastZScore > 0.0) ? (g_darkTheme ? C'248,113,113' : C'220,38,38')
             : (g_darkTheme ? C'52,211,153' : C'5,150,105');

   string nmVal = SVWAP_PFX + "VAL";
   if(ObjectFind(0, nmVal) >= 0)
     {
      ObjectSetString(0, nmVal, OBJPROP_TEXT,
                      StringFormat("VWAP: %s  |  %+.2fs", DoubleToString(g_lastVwap, digs), g_lastZScore));
      ObjectSetInteger(0, nmVal, OBJPROP_COLOR, zClr);
     }

   string nmInfo = SVWAP_PFX + "INFO";
   if(ObjectFind(0, nmInfo) >= 0)
      ObjectSetString(0, nmInfo, OBJPROP_TEXT,
                      StringFormat("%s  |  %.1fs / %.1fs", AnchorLabelText(), InpBand1Mult, InpBand2Mult));
  }

//+------------------------------------------------------------------+
//| MT5 Lifecycle Handlers (excluded under VWAP_UNIT_TEST)           |
//+------------------------------------------------------------------+
#ifndef VWAP_UNIT_TEST
int OnInit()
  {
   SetIndexBuffer(0, BufVwap, INDICATOR_DATA);
   SetIndexBuffer(1, BufUp1,  INDICATOR_DATA);
   SetIndexBuffer(2, BufDn1,  INDICATOR_DATA);
   SetIndexBuffer(3, BufUp2,  INDICATOR_DATA);
   SetIndexBuffer(4, BufDn2,  INDICATOR_DATA);

   for(int p = 0; p < 5; p++)
      PlotIndexSetDouble(p, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   IndicatorSetString(INDICATOR_SHORTNAME, "Anchored Session VWAP");
   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);

   g_darkTheme = (InpTheme == VWAP_THEME_AUTO) ? (!IsChartBgLight()) : (InpTheme == VWAP_THEME_DARK);
   g_brokerOffsetS = ComputeBrokerUtcOffsetSec(TimeTradeServer(), TimeGMT(), InpAutoUtcOffset, InpManualUtcOffset);
   ApplyPlotThemeColors();
   BuildBadge();
   EventSetTimer(1);
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   DeleteVwapObjects();
   ChartRedraw(0);
  }

void OnTimer()
  {
   ulong now = GetTickCount64();
   if(InpTheme == VWAP_THEME_AUTO && (g_lastThemeMs == 0 || now - g_lastThemeMs >= 1000))
     {
      g_lastThemeMs = now;
      bool wantDark = !IsChartBgLight();
      if(wantDark != g_darkTheme)
        {
         g_darkTheme = wantDark;
         ApplyPlotThemeColors();
         BuildBadge();
         UpdateBadge();
         ChartRedraw(0);
        }
     }
  }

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
   if(rates_total < 2)
      return 0;

   // Refresh UTC offset when full recalculation occurs
   if(prev_calculated <= 0)
      g_brokerOffsetS = ComputeBrokerUtcOffsetSec(TimeTradeServer(), TimeGMT(), InpAutoUtcOffset, InpManualUtcOffset);

   int start = (prev_calculated <= 0 || prev_calculated > rates_total) ? 0 : (prev_calculated - 1);
   long prevKey = -1;
   double refPrice = 0.0, sumV = 0.0, sumVd = 0.0, sumVd2 = 0.0;

   // Seed running sums strictly from session start for bit-exact live incremental values
   SeedVwapAccumulator(start, time, high, low, close, tick_volume, volume,
                       g_brokerOffsetS, InpAnchorMode, InpDailyResetUtc,
                       InpPriceSource, InpVolumeMode,
                       prevKey, refPrice, sumV, sumVd, sumVd2);

   double b1 = MathMax(0.0, InpBand1Mult);
   double b2 = MathMax(0.0, InpBand2Mult);

   for(int i = start; i < rates_total; i++)
     {
      double tp = ComputeBarPrice(InpPriceSource, high[i], low[i], close[i]);
      long key = ComputeAnchorSessionKey(time[i] - g_brokerOffsetS, InpAnchorMode, InpDailyResetUtc);
      if(key != prevKey)
        {
         refPrice = tp;
         sumV     = 0.0;
         sumVd    = 0.0;
         sumVd2   = 0.0;
         prevKey  = key;
        }

      double d = tp - refPrice;
      double v = ResolveBarVolume(InpVolumeMode, tick_volume[i], volume[i]);
      sumV   += v;
      sumVd  += v * d;
      sumVd2 += v * d * d;

      double vwap = 0.0, sigma = 0.0;
      ComputeVwapAndSigma(sumV, sumVd, sumVd2, vwap, sigma, refPrice);

      BufVwap[i] = vwap;
      BufUp1[i]  = vwap + b1 * sigma;
      BufDn1[i]  = vwap - b1 * sigma;
      BufUp2[i]  = vwap + b2 * sigma;
      BufDn2[i]  = vwap - b2 * sigma;

      if(i == rates_total - 1)
        {
         g_lastVwap   = vwap;
         g_lastSigma  = sigma;
         g_lastZScore = ComputeSigmaZScore(close[i], vwap, sigma);
        }
     }

   UpdateBadge();
   return rates_total;
  }
#endif
//+------------------------------------------------------------------+
