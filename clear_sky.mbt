///|
// Clear-sky solar irradiance decomposition and tilted-surface modeling.
///|
pub const SOLAR_CONSTANT : Double = 1367.0
pub const DEFAULT_GROUND_ALBEDO : Double = 0.2
pub const DEFAULT_TURBIDITY : Double = 2.0
pub const SNOW_ALBEDO : Double = 0.6
pub const URBAN_ALBEDO : Double = 0.3
pub const WATER_ALBEDO : Double = 0.1
///|
pub fn earth_sun_distance_factor(jd : Double) -> Double {
  let t = @skycal.julian_centuries(jd)
  let m = 357.52911 + 35999.05029 * t - 0.0001537 * t * t
  let e = 0.016708634 - 0.000042037 * t - 0.0000001267 * t * t
  let c = (1.914602 - 0.004817 * t) * @skycal.sin_deg(m) +
    0.019993 * @skycal.sin_deg(2.0 * m)
  let true_long = 280.46646 + 36000.76983 * t + c - 180.0
  let omega = 125.04 - 1934.136 * t
  let _lambda = @skycal.normalize_deg(true_long - 0.00569 - 0.00478 * @skycal.sin_deg(omega))
  let d_au = 1.0 / (1.0 + e * @skycal.cos_deg(m + c))
  1.0 / (d_au * d_au)
}
///|
pub fn airmass_kasten(altitude_deg : Double) -> Double {
  let h = altitude_deg.max(-90.0).min(90.0)
  if h <= -1.0 {
    return 1000000000000000000.0
  }
  let am = 1.0 / (
    @skycal.sin_deg(h) +
    0.50572 * @math.pow(h + (-6.07995), (-1.636))
  )
  am.max(1.0)
}
///|
pub fn solar_incidence_angle(
  tilt_deg : Double,
  panel_az_deg : Double,
  solar_alt_deg : Double,
  solar_az_deg : Double,
) -> Double {
  let cos_incidence =
    @skycal.cos_deg(tilt_deg) * @skycal.sin_deg(solar_alt_deg) +
      @skycal.sin_deg(tilt_deg) * @skycal.cos_deg(solar_alt_deg) *
      @skycal.cos_deg(solar_az_deg - panel_az_deg)
  let clamped = if cos_incidence < -1.0 { -1.0 } else { if cos_incidence > 1.0 { 1.0 } else { cos_incidence } }
  @skycal.acos_deg(clamped)
}
///|
pub fn az_north0_to_south0(az_north_deg : Double) -> Double {
  @skycal.normalize_deg(az_north_deg + 180.0)
}
///|
pub fn dni_clear_sky(
  solar_alt_deg : Double,
  turbidity : Double,
  jd : Double,
) -> Double {
  if solar_alt_deg <= 0.0 {
    return 0.0
  }
  let am = airmass_kasten(solar_alt_deg).max(1.0).min(38.0)
  let e_factor = earth_sun_distance_factor(jd)
  let i0 = SOLAR_CONSTANT * e_factor
  let tr = @math.pow(0.72, turbidity * @math.pow(am, 0.65))
  i0 * tr
}
///|
pub fn ghi_clear_sky(
  solar_alt_deg : Double,
  turbidity : Double,
  jd : Double,
) -> Double {
  if solar_alt_deg <= 0.0 {
    return 0.0
  }
  let am = airmass_kasten(solar_alt_deg)
  let tr = @math.pow(0.75, turbidity * @math.pow(am, 0.6))
  let beam_horiz = dni_clear_sky(solar_alt_deg, turbidity, jd) * @skycal.sin_deg(solar_alt_deg)
  let clearness = tr
  let diff_frac = if clearness < 0.22 { 1.0 } else { if clearness < 0.8 { 0.9 - clearness } else { 0.1 } }
  beam_horiz / (1.0 - diff_frac)
}
///|
pub fn hay_tilted(
  ghi_whm2 : Double,
  dni_whm2 : Double,
  solar_alt_deg : Double,
  incidence_deg : Double,
  tilt_deg : Double,
  ground_albedo : Double,
) -> Double {
  if solar_alt_deg <= 0.0 {
    return 0.0
  }
  let beam_denom = @skycal.sin_deg(solar_alt_deg)
  let beam_tilt = if beam_denom > 0.01 {
    dni_whm2 * (@skycal.cos_deg(incidence_deg) / beam_denom).max(0.0)
  } else {
    0.0
  }
  let beam_horiz = dni_whm2 * @skycal.sin_deg(solar_alt_deg)
  let diffuse_horiz = (ghi_whm2 - beam_horiz).max(0.0)
  let sky_diff = diffuse_horiz * (1.0 + @skycal.cos_deg(tilt_deg)) / 2.0
  let ground_refl = ghi_whm2 * ground_albedo * (1.0 - @skycal.cos_deg(tilt_deg)) / 2.0
  beam_tilt + sky_diff + ground_refl
}
///|
pub fn clear_sky_tilted_irradiance(
  jd : Double,
  pos : @skycal.GeoPos,
  tilt_deg : Double,
  panel_az_deg : Double,
  ground_albedo : Double,
  turbidity : Double,
) -> Double {
  let sp = @skycal.sun_position(jd, pos)
  let alt = sp.get_altitude()
  if alt <= 0.0 {
    return 0.0
  }
  let az_n0 = sp.get_azimuth()
  let az_s0 = az_north0_to_south0(az_n0)
  let inc = solar_incidence_angle(tilt_deg, panel_az_deg, alt, az_s0)
  let ghi = ghi_clear_sky(alt, turbidity, jd)
  let dni = dni_clear_sky(alt, turbidity, jd)
  hay_tilted(ghi, dni, alt, inc, tilt_deg, ground_albedo)
}
///|
pub enum TurbidityPreset {
  Clear
  Standard
  Hazy
  Smoggy
  Desert
  Maritime
}
pub fn turbidity_from_preset(p : TurbidityPreset) -> Double {
  match p {
    Clear => 1.0
    Standard => 2.0
    Hazy => 3.0
    Smoggy => 5.0
    Desert => 2.5
    Maritime => 2.2
  }
}
pub fn beam_normal_from_ghi_dni(ghi_whm2 : Double, beam_horiz_whm2 : Double, solar_alt_deg : Double) -> Double {
  let s = @skycal.sin_deg(solar_alt_deg)
  if s < 0.01 { return 0.0 }
  beam_horiz_whm2 / s
}
pub fn diffuse_horizontal(ghi_whm2 : Double, dni_whm2 : Double, solar_alt_deg : Double) -> Double {
  (ghi_whm2 - dni_whm2 * @skycal.sin_deg(solar_alt_deg)).max(0.0)
}
pub fn diffuse_fraction_reindl(kt : Double, _solar_alt_deg : Double) -> Double {
  let kt_safe = kt.max(0.0).min(1.0)
  if kt_safe > 0.8 { return 0.0 }
  if kt_safe < 0.2 { return 1.0 }
  let x = (kt_safe - 0.2) / 0.6
  (1.0 - x).min(1.0).max(0.0)
}
pub fn daylight_hours(
  year : Int32, month : Int32, day : Int32,
  pos : @skycal.GeoPos, turbidity : Double, threshold_whm2 : Double,
) -> Double {
  let jd_start = @skycal.julian_date(year, month, day, 0, 0, 0)
  let mut hours_above = 0.0
  for i in 0..<720 {
    let t_h = (i.to_double() * 2.0) / 60.0
    let jd = jd_start + t_h / 24.0
    let sp = @skycal.sun_position(jd, pos)
    let alt = sp.get_altitude()
    if alt > 0.0 {
      let ghi = ghi_clear_sky(alt, turbidity, jd)
      if ghi > threshold_whm2 { hours_above = hours_above + 2.0 / 60.0 }
    }
  }
  hours_above
}
pub fn annual_daylight_hours(year : Int32, pos : @skycal.GeoPos, turbidity : Double) -> Double {
  let mut total = 0.0
  for m in 1..<=12 {
    for d in 1..<=days_in_month_public(year, m) {
      total = total + daylight_hours(year, m, d, pos, turbidity, 1.0)
    }
  }
  total
}
pub fn days_in_month_public(year : Int32, month : Int32) -> Int32 {
  match month {
    2 => if (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 { 29 } else { 28 }
    4 | 6 | 9 | 11 => 30
    _ => 31
  }
}
