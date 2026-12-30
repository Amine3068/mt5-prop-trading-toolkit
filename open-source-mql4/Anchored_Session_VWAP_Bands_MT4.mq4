//+------------------------------------------------------------------+
//|                              Anchored_Session_VWAP_Bands_MT4.mq4 |
//|                                        Copyright Aminou Tcha Abi |
//|                     https://www.mql5.com/en/users/electron3068   |
//+------------------------------------------------------------------+
#ifndef VWAP4_UNIT_TEST
#property copyright   "Copyright Aminou Tcha Abi"
#property link        "https://www.mql5.com/en/users/electron3068"
#property version     "1.00"
#property strict
#property description "Anchored Session VWAP for MetaTrader 4 with exact volume-weighted Std Dev Bands (+/-1s, +/-2s)."
#property description "Anchor-shifted variance prevents floating-point cancellation on BTCUSD, US30 & Gold."
#property description "4 UTC anchors, auto UTC offset, auto Dark/Light badge & 5 non-repainting iCustom buffers."
#property indicator_chart_window
#property indicator_buffers 5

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
enum ENUM_VWAP4_ANCHOR
  {
   VWAP4_DAILY_UTC   = 0, // Daily Reset (Custom UTC Hour)
   VWAP4_WEEKLY      = 1, // Weekly (Monday 00:00 UTC)
   VWAP4_LONDON_OPEN = 2, // London Open (07:00 UTC)
   VWAP4_NY_OPEN     = 3  // New York Open (12:00 UTC)
  };

enum ENUM_VWAP4_PRICE
  {
   VWAP4_PRICE_TYPICAL  = 0, // Typical (H + L + C) / 3
   VWAP4_PRICE_WEIGHTED = 1, // Weighted (H + L + 2C) / 4
   VWAP4_PRICE_CLOSE    = 2  // Close
  };

enum ENUM_VWAP4_THEME
  {
   VWAP4_THEME_AUTO  = 0, // Auto-Detect Chart Dark/Light
   VWAP4_THEME_DARK  = 1, // Obsidian Dark
   VWAP4_THEME_LIGHT = 2  // Clean Light
  };

enum ENUM_VWAP4_CORNER
  {
   VWAP4_TOP_LEFT     = 0, // Top Left
   VWAP4_TOP_RIGHT    = 1, // Top Right
   VWAP4_BOTTOM_LEFT  = 2, // Bottom Left
   VWAP4_BOTTOM_RIGHT = 3  // Bottom Right
  };

//--- 1. Anchor & Session Alignment
extern ENUM_VWAP4_ANCHOR InpAnchorMode      = VWAP4_DAILY_UTC;     // Anchor reset mode
extern int               InpDailyResetUtc   = 0;                   // Daily reset hour (UTC 0..23)
extern bool              InpAutoUtcOffset   = true;                // Auto-detect broker UTC offset
extern int               InpManualUtcOffset = 0;                   // Manual broker-UTC offset (hrs)

//--- 2. Calculation & Sigma Bands
extern ENUM_VWAP4_PRICE  InpPriceSource     = VWAP4_PRICE_TYPICAL; // Price source
extern double            InpBand1Mult       = 1.0;                 // Inner band multiplier (sigma)
extern double            InpBand2Mult       = 2.0;                 // Outer band multiplier (sigma)
extern bool              InpShowBand1       = true;                // Show +/-1 sigma bands
extern bool              InpShowBand2       = true;                // Show +/-2 sigma bands

//--- 3. Compact Status Badge & Theme
extern bool              InpShowBadge       = true;                // Show live VWAP / sigma badge
extern ENUM_VWAP4_THEME  InpTheme           = VWAP4_THEME_AUTO;    // Color palette mode
extern ENUM_VWAP4_CORNER InpBadgeCorner     = VWAP4_TOP_RIGHT;     // Badge corner anchor
extern int               InpBadgeX          = 14;                  // Badge horizontal margin (px)
extern int               InpBadgeY          = 20;                  // Badge vertical margin (px)

//--- Constants
#define SVWAP4_PFX     "SVWAP4_"
#define SVWAP4_BADGE_W 236
#define SVWAP4_BADGE_H 68

//--- Indicator Buffers (series-indexed: [0] = newest bar)
double BufVwap4[];
double BufUp1_4[];
double BufDn1_4[];
double BufUp2_4[];
double BufDn2_4[];

//--- Runtime State
bool   g_vw4Dark      = true;
bool   g_vw4Built     = false;
int    g_vw4OffsetS   = 0;
double g_vw4LastVwap  = 0.0;
double g_vw4LastSigma = 0.0;
double g_vw4LastZ     = 0.0;
uint   g_vw4ThemeMs   = 0;

//+------------------------------------------------------------------+
//| Pure Calculation Helpers (directly tested via VWAP4_UNIT_TEST)   |
//+------------------------------------------------------------------+
int Vwap4_BrokerUtcOffsetSec(const datetime serverTime,
                             const datetime gmtTime,
                             const bool useAuto,
                             const int manualHours)
  {
   if(!useAuto)
      return manualHours * 3600;
   long raw = (long)serverTime - (long)gmtTime;
   // Guard disconnected / Tester anomalies beyond +/-14 hours
   if(raw < -50400 || raw > 50400)
      return manualHours * 3600;
   long rounded = (long)MathRound((double)raw / 900.0) * 900;
   return (int)rounded;
  }

long Vwap4_AnchorSessionKey(const datetime utcTime,
                            const ENUM_VWAP4_ANCHOR mode,
                            const int dailyResetUtc)
  {
   if(mode == VWAP4_WEEKLY)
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
   if(mode == VWAP4_DAILY_UTC)
      shiftHours = MathMax(0, MathMin(23, dailyResetUtc));
   else if(mode == VWAP4_LONDON_OPEN)
      shiftHours = 7;
   else
      shiftHours = 12; // VWAP4_NY_OPEN

   long shifted = (long)utcTime - (long)(shiftHours * 3600);
   if(shifted < 0)
      return 0;
   return shifted / 86400;
  }

double Vwap4_BarPrice(const ENUM_VWAP4_PRICE mode,
                      const double high,
                      const double low,
                      const double close)
  {
   if(mode == VWAP4_PRICE_WEIGHTED)
      return (high + low + 2.0 * close) * 0.25;
   if(mode == VWAP4_PRICE_CLOSE)
      return close;
   return (high + low + close) / 3.0;
  }

double Vwap4_ResolveVol(const long tickVol)
  {
   return (tickVol > 0) ? (double)tickVol : 1.0;
  }

//--- Anchor-shifted variance prevents catastrophic cancellation on BTCUSD / US30 / XAUUSD
void Vwap4_ComputeMeanSigma(const double sumV,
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

double Vwap4_ZScore(const double price,
                    const double vwap,
                    const double sigma)
  {
   if(sigma <= 1e-12)
      return 0.0;
   return (price - vwap) / sigma;
  }

ENUM_BASE_CORNER Vwap4_BaseCorner(const ENUM_VWAP4_CORNER c)
  {
   if(c == VWAP4_TOP_RIGHT)
      return CORNER_RIGHT_UPPER;
   if(c == VWAP4_BOTTOM_LEFT)
      return CORNER_LEFT_LOWER;
   if(c == VWAP4_BOTTOM_RIGHT)
      return CORNER_RIGHT_LOWER;
   return CORNER_LEFT_UPPER;
  }

//--- Series-indexed accumulator seeding ([0]=newest, [ratesTotal-1]=oldest)
//--- Seeds sums strictly for bars OLDER than startIdx (k = startIdx+1 .. firstIdx)
//--- so looping `for(int i = startIdx; i >= 0; i--)` matches full recalculation bit-for-bit.
void Vwap4_SeedAccumulatorSeries(const int startIdx,
                                 const int ratesTotal,
                                 const datetime &time[],
                                 const double &high[],
                                 const double &low[],
                                 const double &close[],
                                 const long &tickVol[],
                                 const int brokerOffsetS,
                                 const ENUM_VWAP4_ANCHOR anchorMode,
                                 const int dailyResetUtc,
                                 const ENUM_VWAP4_PRICE priceMode,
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

   int prevIdx = startIdx + 1;
   if(prevIdx >= ratesTotal || prevIdx < 0)
      return;

   long targetKey = Vwap4_AnchorSessionKey(time[prevIdx] - brokerOffsetS, anchorMode, dailyResetUtc);
   int maxIdx = MathMin(ratesTotal - 1, prevIdx + 2000);
   int firstIdx = prevIdx;
   for(int k = prevIdx + 1; k <= maxIdx; k++)
     {
      long mk = Vwap4_AnchorSessionKey(time[k] - brokerOffsetS, anchorMode, dailyResetUtc);
      if(mk != targetKey)
         break;
      firstIdx = k;
     }

   // Accumulate forward chronologically (oldest -> prevIdx) shifted by session-open price
   double refPrice = Vwap4_BarPrice(priceMode, high[firstIdx], low[firstIdx], close[firstIdx]);
   double sumV = 0.0, sumVd = 0.0, sumVd2 = 0.0;
   for(int k = firstIdx; k >= prevIdx; k--)
     {
      double tp = Vwap4_BarPrice(priceMode, high[k], low[k], close[k]);
      double d  = tp - refPrice;
      double v  = Vwap4_ResolveVol(tickVol[k]);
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
//| Theme, Badge & MQL4 Lifecycle (excluded under VWAP4_UNIT_TEST)   |
//+------------------------------------------------------------------+
#ifndef VWAP4_UNIT_TEST
bool Vwap4_IsBgLight()
  {
   long bg = ChartGetInteger(0, CHART_COLOR_BACKGROUND, 0);
   int r = (int)(bg & 0xFF);
   int g = (int)((bg >> 8) & 0xFF);
   int b = (int)((bg >> 16) & 0xFF);
   return ((0.299 * r + 0.587 * g + 0.114 * b) > 140.0);
  }

string Vwap4_AnchorLabel()
  {
   if(InpAnchorMode == VWAP4_WEEKLY)
      return "Weekly (Mon 00 UTC)";
   if(InpAnchorMode == VWAP4_LONDON_OPEN)
      return "London (07 UTC)";
   if(InpAnchorMode == VWAP4_NY_OPEN)
      return "New York (12 UTC)";
   return StringFormat("Daily (%02d UTC)", MathMax(0, MathMin(23, InpDailyResetUtc)));
  }

void Vwap4_DeleteObjects()
  {
   for(int i = ObjectsTotal(0, -1, -1) - 1; i >= 0; i--)
     {
      string nm = ObjectName(0, i);
      if(StringFind(nm, SVWAP4_PFX) == 0)
         ObjectDelete(0, nm);
     }
  }

void Vwap4_ApplyPlotColors()
  {
   color cVwap = g_vw4Dark ? C'251,191,36' : C'217,119,6';
   color cS1   = g_vw4Dark ? C'56,189,248' : C'2,132,199';
   color cUp2  = g_vw4Dark ? C'248,113,113' : C'220,38,38';
   color cDn2  = g_vw4Dark ? C'52,211,153' : C'5,150,105';

   SetIndexStyle(0, DRAW_LINE, STYLE_SOLID, 2, cVwap);
   SetIndexStyle(1, InpShowBand1 ? DRAW_LINE : DRAW_NONE, STYLE_DASH, 1, cS1);
   SetIndexStyle(2, InpShowBand1 ? DRAW_LINE : DRAW_NONE, STYLE_DASH, 1, cS1);
   SetIndexStyle(3, InpShowBand2 ? DRAW_LINE : DRAW_NONE, STYLE_DOT,  1, cUp2);
   SetIndexStyle(4, InpShowBand2 ? DRAW_LINE : DRAW_NONE, STYLE_DOT,  1, cDn2);
  }

void Vwap4_BuildBadge()
  {
   Vwap4_DeleteObjects();
   if(!InpShowBadge)
     {
      g_vw4Built = false;
      return;
     }

   ENUM_BASE_CORNER corner = Vwap4_BaseCorner(InpBadgeCorner);
   bool rightEdge = (InpBadgeCorner == VWAP4_TOP_RIGHT || InpBadgeCorner == VWAP4_BOTTOM_RIGHT);
   bool botEdge   = (InpBadgeCorner == VWAP4_BOTTOM_LEFT || InpBadgeCorner == VWAP4_BOTTOM_RIGHT);
   int rectX = rightEdge ? (InpBadgeX + SVWAP4_BADGE_W) : InpBadgeX;
   int rectY = botEdge   ? (InpBadgeY + SVWAP4_BADGE_H) : InpBadgeY;
   int padX  = rightEdge ? (rectX - 10) : (InpBadgeX + 10);
   int topY  = botEdge   ? (InpBadgeY + SVWAP4_BADGE_H - 7) : (InpBadgeY + 7);
   int dir   = botEdge   ? -1 : 1;

   color cBg  = g_vw4Dark ? C'11,16,28'    : C'248,250,252';
   color cHdr = g_vw4Dark ? C'20,28,45'    : C'241,245,249';
   color cBrd = g_vw4Dark ? C'40,54,82'    : C'203,213,225';
   color cTxt = g_vw4Dark ? C'241,245,249' : C'15,23,42';
   color cMut = g_vw4Dark ? C'148,163,184' : C'71,85,105';
   color cAcc = g_vw4Dark ? C'251,191,36'  : C'217,119,6';

   string nmBg = SVWAP4_PFX + "BG";
   ObjectCreate(0, nmBg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, nmBg, OBJPROP_CORNER, corner);
   ObjectSetInteger(0, nmBg, OBJPROP_XDISTANCE, rectX);
   ObjectSetInteger(0, nmBg, OBJPROP_YDISTANCE, rectY);
   ObjectSetInteger(0, nmBg, OBJPROP_XSIZE, SVWAP4_BADGE_W);
   ObjectSetInteger(0, nmBg, OBJPROP_YSIZE, SVWAP4_BADGE_H);
   ObjectSetInteger(0, nmBg, OBJPROP_BGCOLOR, cBg);
   ObjectSetInteger(0, nmBg, OBJPROP_COLOR, cBrd);
   ObjectSetInteger(0, nmBg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, nmBg, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nmBg, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, nmBg, OBJPROP_BACK, false);

   string nmHdr = SVWAP4_PFX + "HDR";
   ObjectCreate(0, nmHdr, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, nmHdr, OBJPROP_CORNER, corner);
   ObjectSetInteger(0, nmHdr, OBJPROP_XDISTANCE, rectX);
   ObjectSetInteger(0, nmHdr, OBJPROP_YDISTANCE, rectY);
   ObjectSetInteger(0, nmHdr, OBJPROP_XSIZE, SVWAP4_BADGE_W);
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
   color  lblClrs[3];
   lblClrs[0] = cTxt;
   lblClrs[1] = cAcc;
   lblClrs[2] = cMut;

   for(int i = 0; i < 3; i++)
     {
      string nm = SVWAP4_PFX + lblNames[i];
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
   g_vw4Built = true;
  }

void Vwap4_UpdateBadge()
  {
   if(!InpShowBadge)
      return;
   if(!g_vw4Built)
      Vwap4_BuildBadge();

   color zClr = g_vw4Dark ? C'251,191,36' : C'217,119,6';
   if(MathAbs(g_vw4LastZ) >= InpBand2Mult)
      zClr = (g_vw4LastZ > 0.0) ? (g_vw4Dark ? C'248,113,113' : C'220,38,38')
                                : (g_vw4Dark ? C'52,211,153'  : C'5,150,105');

   string nmVal = SVWAP4_PFX + "VAL";
   if(ObjectFind(0, nmVal) >= 0)
     {
      ObjectSetString(0, nmVal, OBJPROP_TEXT,
                      StringFormat("VWAP: %s  |  %+.2fs", DoubleToString(g_vw4LastVwap, _Digits), g_vw4LastZ));
      ObjectSetInteger(0, nmVal, OBJPROP_COLOR, zClr);
     }
   string nmInfo = SVWAP4_PFX + "INFO";
   if(ObjectFind(0, nmInfo) >= 0)
      ObjectSetString(0, nmInfo, OBJPROP_TEXT,
                      StringFormat("%s  |  %.1fs / %.1fs", Vwap4_AnchorLabel(), InpBand1Mult, InpBand2Mult));
  }

int OnInit()
  {
   SetIndexBuffer(0, BufVwap4);
   SetIndexBuffer(1, BufUp1_4);
   SetIndexBuffer(2, BufDn1_4);
   SetIndexBuffer(3, BufUp2_4);
   SetIndexBuffer(4, BufDn2_4);

   SetIndexLabel(0, "VWAP");
   SetIndexLabel(1, "+1 Sigma");
   SetIndexLabel(2, "-1 Sigma");
   SetIndexLabel(3, "+2 Sigma");
   SetIndexLabel(4, "-2 Sigma");

   for(int p = 0; p < 5; p++)
      SetIndexEmptyValue(p, EMPTY_VALUE);

   IndicatorShortName("Anchored Session VWAP");
   IndicatorDigits(_Digits);

   g_vw4Dark = (InpTheme == VWAP4_THEME_AUTO) ? (!Vwap4_IsBgLight()) : (InpTheme == VWAP4_THEME_DARK);
   g_vw4OffsetS = Vwap4_BrokerUtcOffsetSec(TimeCurrent(), TimeGMT(), InpAutoUtcOffset, InpManualUtcOffset);
   Vwap4_ApplyPlotColors();
   Vwap4_BuildBadge();
   EventSetTimer(1);
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Vwap4_DeleteObjects();
   ChartRedraw(0);
  }

void OnTimer()
  {
   uint now = GetTickCount();
   if(InpTheme == VWAP4_THEME_AUTO && (g_vw4ThemeMs == 0 || (uint)(now - g_vw4ThemeMs) >= 1000))
     {
      g_vw4ThemeMs = now;
      bool wantDark = !Vwap4_IsBgLight();
      if(wantDark != g_vw4Dark)
        {
         g_vw4Dark = wantDark;
         Vwap4_ApplyPlotColors();
         Vwap4_BuildBadge();
         Vwap4_UpdateBadge();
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

   if(prev_calculated <= 0)
      g_vw4OffsetS = Vwap4_BrokerUtcOffsetSec(TimeCurrent(), TimeGMT(), InpAutoUtcOffset, InpManualUtcOffset);

   int start = (prev_calculated <= 0 || prev_calculated > rates_total)
               ? (rates_total - 1)
               : (rates_total - prev_calculated);
   if(start >= rates_total)
      start = rates_total - 1;
   if(start < 0)
      start = 0;

   long prevKey = -1;
   double refPrice = 0.0, sumV = 0.0, sumVd = 0.0, sumVd2 = 0.0;

   Vwap4_SeedAccumulatorSeries(start, rates_total, time, high, low, close, tick_volume,
                               g_vw4OffsetS, InpAnchorMode, InpDailyResetUtc, InpPriceSource,
                               prevKey, refPrice, sumV, sumVd, sumVd2);

   double b1 = MathMax(0.0, InpBand1Mult);
   double b2 = MathMax(0.0, InpBand2Mult);

   // Loop chronologically from oldest needed bar (start) down to live bar (0)
   for(int i = start; i >= 0; i--)
     {
      double tp  = Vwap4_BarPrice(InpPriceSource, high[i], low[i], close[i]);
      long   key = Vwap4_AnchorSessionKey(time[i] - g_vw4OffsetS, InpAnchorMode, InpDailyResetUtc);
      if(key != prevKey)
        {
         refPrice = tp;
         sumV     = 0.0;
         sumVd    = 0.0;
         sumVd2   = 0.0;
         prevKey  = key;
        }

      double d = tp - refPrice;
      double v = Vwap4_ResolveVol(tick_volume[i]);
      sumV   += v;
      sumVd  += v * d;
      sumVd2 += v * d * d;

      double vwap = 0.0, sigma = 0.0;
      Vwap4_ComputeMeanSigma(sumV, sumVd, sumVd2, vwap, sigma, refPrice);

      BufVwap4[i] = vwap;
      BufUp1_4[i] = vwap + b1 * sigma;
      BufDn1_4[i] = vwap - b1 * sigma;
      BufUp2_4[i] = vwap + b2 * sigma;
      BufDn2_4[i] = vwap - b2 * sigma;

      if(i == 0)
        {
         g_vw4LastVwap  = vwap;
         g_vw4LastSigma = sigma;
         g_vw4LastZ     = Vwap4_ZScore(close[0], vwap, sigma);
        }
     }

   Vwap4_UpdateBadge();
   return rates_total;
  }
#endif
//+------------------------------------------------------------------+
