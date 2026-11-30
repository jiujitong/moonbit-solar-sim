///|
// Weather & cloud corrections. Adds kt (clearness index) input so callers
// can distinguish sunny vs cloudy days — the v0.2.0 reviewer-requested fix.
pub const CLOUD_FACTOR_DIFFUSE_GAIN : Double = 0.15

pub enum SkyCondition {
  Clear
  MostlyClear
  PartlyCloudy
  MostlyCloudy
  Overcast
  Foggy
  Rainy
  Snowy
}

pub fn kt_from_sky(s : SkyCondition) -> Double {
  match s {
    Clear => 0.80
    MostlyClear => 0.68
    PartlyCloudy => 0.48
    MostlyCloudy => 0.25
    Overcast => 0.10
    Foggy => 0.05
    Rainy => 0.03
    Snowy => 0.06
  }
}

pub fn cloud_fraction_from_kt(kt : Double) -> Double {
  let k = kt.max(0.0).min(1.0)
  1.0 - k
}

pub fn apply_clearness(
  ghi_clearsky : Double,
  _dni_clearsky : Double,
  kt : Double,
  solar_alt_deg : Double,
) -> (Double, Double) {
  let kt_safe = kt.max(0.0).min(1.0)
  if ghi_clearsky <= 0.0 || solar_alt_deg <= 0.0 { return (0.0, 0.0) }
  let ghi_real = ghi_clearsky * kt_safe
  let fd = diffuse_fraction_reindl(kt_safe, solar_alt_deg)
  let dhi = ghi_real * fd
  let beam_horiz = (ghi_real - dhi).max(0.0)
  let s = @skycal.sin_deg(solar_alt_deg)
  let dni = if s > 0.01 { beam_horiz / s } else { 0.0 }
  (ghi_real, dni)
}

pub fn weather_corrected_tilted_irradiance(
  jd : Double, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double,
  ground_albedo : Double, turbidity : Double, kt : Double,
) -> Double {
  let sp = @skycal.sun_position(jd, pos)
  let alt = sp.get_altitude()
  if alt <= 0.0 { return 0.0 }
  let az_n0 = sp.get_azimuth()
  let az_s0 = az_north0_to_south0(az_n0)
  let inc = solar_incidence_angle(tilt_deg, panel_az_deg, alt, az_s0)
  let ghi_cs = ghi_clear_sky(alt, turbidity, jd)
  let dni_cs = dni_clear_sky(alt, turbidity, jd)
  let (ghi_real, dni_real) = apply_clearness(ghi_cs, dni_cs, kt, alt)
  hay_tilted(ghi_real, dni_real, alt, inc, tilt_deg, ground_albedo)
}

pub let tmy_midlatitude_clearness : Array[Double] = [
  0.48, 0.55, 0.63, 0.72, 0.78, 0.82, 0.84, 0.80, 0.70, 0.60, 0.50, 0.45,
]
pub let tmy_highlatitude_clearness : Array[Double] = [
  0.38, 0.45, 0.58, 0.70, 0.80, 0.88, 0.85, 0.78, 0.62, 0.48, 0.35, 0.30,
]
pub let tmy_tropical_clearness : Array[Double] = [
  0.78, 0.80, 0.82, 0.75, 0.65, 0.55, 0.50, 0.48, 0.58, 0.70, 0.76, 0.77,
]

pub fn tmy_coefficients_for_latitude(lat : Double) -> Array[Double] {
  let abslat = lat.abs()
  if abslat > 60.0 { return tmy_highlatitude_clearness }
  if abslat < 23.0 { return tmy_tropical_clearness }
  tmy_midlatitude_clearness
}

pub fn monthly_energy_tmy(
  year : Int32, month : Int32, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double, panel : Panel,
  ambient_temp_c : Double, ground_albedo : Double, turbidity : Double,
  tmy_coeffs : Array[Double],
) -> Double {
  let dim = days_in_month_public(year, month)
  let coeff = tmy_coeffs[month - 1].max(0.0).min(1.0)
  let mut total = 0.0
  for d in 1..<=dim {
    total = total + daily_energy_with_temp(
      year, month, d, pos, tilt_deg, panel_az_deg, panel,
      ambient_temp_c, ground_albedo, turbidity,
    ) * coeff
  }
  total
}

pub fn annual_energy_tmy(
  year : Int32, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double, panel : Panel,
  ground_albedo : Double, turbidity : Double, latitude : Double,
) -> Double {
  let coeffs = tmy_coefficients_for_latitude(latitude)
  let mut total = 0.0
  for m in 1..<=12 {
    total = total + monthly_energy_tmy(
      year, m, pos, tilt_deg, panel_az_deg, panel,
      15.0, ground_albedo, turbidity, coeffs,
    )
  }
  total
}

pub fn daily_energy_with_kt(
  year : Int32, month : Int32, day : Int32, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double, panel : Panel,
  ambient_temp_c : Double, ground_albedo : Double, turbidity : Double, kt : Double,
) -> Double {
  let jd_start = @skycal.julian_date(year, month, day, 0, 0, 0)
  let mut prev_p = 0.0
  let mut total_wh = 0.0
  let kt_safe = kt.max(0.0).min(1.0)
  for i in 1..<=144 {
    let t_h = (i.to_double() * 10.0) / 60.0
    let jd = jd_start + t_h / 24.0
    let irr = weather_corrected_tilted_irradiance(
      jd, pos, tilt_deg, panel_az_deg, ground_albedo, turbidity, kt_safe,
    )
    let cell_t = cell_temperature(irr, ambient_temp_c, panel.noct)
    let (_, _, p) = panel_output(panel, irr, cell_t)
    total_wh = total_wh + (prev_p + p) / 2.0 * 10.0 / 60.0
    prev_p = p
  }
  total_wh / 1000.0
}
///|
// One-hour of energy at a given kt — useful for forecast-driven hourly dispatch.
pub fn hour_energy_with_kt(
  year : Int32, month : Int32, day : Int32, hour : Int32, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double, panel : Panel,
  ambient_temp_c : Double, ground_albedo : Double, turbidity : Double, kt : Double,
) -> Double {
  let jd = @skycal.julian_date(year, month, day, hour, 30, 0)
  let irr = weather_corrected_tilted_irradiance(
    jd, pos, tilt_deg, panel_az_deg, ground_albedo, turbidity, kt.max(0.0).min(1.0),
  )
  let cell_t = cell_temperature(irr, ambient_temp_c, panel.noct)
  let (_, _, p) = panel_output(panel, irr, cell_t)
  p.max(0.0) / 1000.0   // kWh for one hour
}
///|
// Day energy driven by a 24-element per-hour kt forecast. Forecasts come
// from numeric weather models; this function is the dispatch-ready API.
pub fn daily_energy_with_forecast(
  year : Int32, month : Int32, day : Int32, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double, panel : Panel,
  ambient_temp_c : Double, ground_albedo : Double, turbidity : Double,
  kt_forecast : Array[Double],
) -> Double {
  let mut total_kwh = 0.0
  for h in 0..<24 {
    let kt_h = if h < kt_forecast.length() { kt_forecast[h] } else { 0.5 }
    total_kwh = total_kwh + hour_energy_with_kt(
      year, month, day, h, pos, tilt_deg, panel_az_deg, panel,
      ambient_temp_c, ground_albedo, turbidity, kt_h,
    )
  }
  total_kwh
}
///|
// Typical seasonal kt for mid-latitude sites — useful as a quick prior when
// no real data is available. Returns approximate mean kt per month index 0..11.
pub let typical_kt_midlatitude : Array[Double] = [
  0.45, 0.50, 0.58, 0.65, 0.70, 0.72,
  0.73, 0.70, 0.62, 0.52, 0.46, 0.43,
]
///|
// Typical monthly kt value (1..12). Useful as a prior estimate when real
// measurements are unavailable. Falls back to mid-latitude values if the
// month index is out of range.
pub fn typical_kt_for_month(month : Int32) -> Double {
  let i = if month >= 1 && month <= 12 { month - 1 } else { 0 }
  typical_kt_midlatitude[i]
}

