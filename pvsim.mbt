///|
// PV panel modeling and energy yield estimation.
pub const ALPHA_TEMP_COEFF : Double = -0.004
pub const STC_TEMPERATURE : Double = 25.0
pub const STC_IRRADIANCE : Double = 1000.0
pub const AMBIENT_TEMP_STC : Double = 25.0
pub const DEFAULT_NOCT : Double = 48.0

pub struct Panel {
  peak_power_w : Double
  isc_stc : Double
  voc_stc : Double
  ff_stc : Double
  area_m2 : Double
  noct : Double
  alpha_temp : Double
}
pub fn Panel::get_peak_power(self : Panel) -> Double { self.peak_power_w }
pub fn Panel::get_isc_stc(self : Panel) -> Double { self.isc_stc }
pub fn Panel::get_voc_stc(self : Panel) -> Double { self.voc_stc }
pub fn Panel::get_ff_stc(self : Panel) -> Double { self.ff_stc }
pub fn Panel::get_area_m2(self : Panel) -> Double { self.area_m2 }
pub fn Panel::get_noct(self : Panel) -> Double { self.noct }

pub fn make_silicon_panel(peak_power_w : Double, area_m2 : Double) -> Panel {
  let ff = 0.75
  let voc = 38.0
  let isc = peak_power_w / (voc * ff)
  Panel::{ peak_power_w, isc_stc: isc, voc_stc: voc, ff_stc: ff, area_m2, noct: DEFAULT_NOCT, alpha_temp: ALPHA_TEMP_COEFF }
}

pub fn cell_temperature(irradiance_whm2 : Double, ambient_temp_c : Double, noct : Double) -> Double {
  ambient_temp_c + irradiance_whm2 * (noct - 20.0) / 800.0
}

pub fn panel_output(panel : Panel, irradiance_whm2 : Double, cell_temp_c : Double) -> (Double, Double, Double) {
  let g = irradiance_whm2.max(0.0)
  if g < 1.0 { return (0.0, 0.0, 0.0) }
  let t_stc = STC_TEMPERATURE
  let isc = panel.isc_stc * (g / STC_IRRADIANCE) * (1.0 + 0.0005 * (cell_temp_c - t_stc))
  let voc = panel.voc_stc * (1.0 + panel.alpha_temp * (cell_temp_c - t_stc))
  let ff = panel.ff_stc * (1.0 + 0.001 * (cell_temp_c - t_stc))
  let power = isc * voc * ff
  let i = power / voc.max(0.1)
  (i.max(0.0), voc.max(0.0), power.max(0.0))
}

pub fn daily_energy(year : Int32, month : Int32, day : Int32, pos : @skycal.GeoPos, tilt_deg : Double, panel_az_deg : Double, panel : Panel) -> Double {
  daily_energy_with_temp(year, month, day, pos, tilt_deg, panel_az_deg, panel, 15.0, 0.2, DEFAULT_TURBIDITY)
}

pub fn daily_energy_with_temp(
  year : Int32, month : Int32, day : Int32, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double, panel : Panel,
  ambient_temp_c : Double, ground_albedo : Double, turbidity : Double,
) -> Double {
  let jd_start = @skycal.julian_date(year, month, day, 0, 0, 0)
  let step_hours = 10.0 / 60.0
  let mut energy_wh = 0.0
  let mut prev_power = 0.0
  for i in 1..<=144 {
    let jd = jd_start + (i.to_double() * step_hours) / 24.0
    let irr = clear_sky_tilted_irradiance(jd, pos, tilt_deg, panel_az_deg, ground_albedo, turbidity)
    let cell_t = cell_temperature(irr, ambient_temp_c, panel.noct)
    let (_, _, power_w) = panel_output(panel, irr, cell_t)
    energy_wh = energy_wh + (prev_power + power_w) / 2.0 * step_hours
    prev_power = power_w
  }
  energy_wh / 1000.0
}

pub fn monthly_energy(year : Int32, month : Int32, pos : @skycal.GeoPos, tilt_deg : Double, panel_az_deg : Double, panel : Panel, ambient_temp_c : Double, ground_albedo : Double, turbidity : Double) -> Double {
  let mut total = 0.0
  for d in 1..<=days_in_month(year, month) {
    total = total + daily_energy_with_temp(year, month, d, pos, tilt_deg, panel_az_deg, panel, ambient_temp_c, ground_albedo, turbidity)
  }
  total
}

pub fn annual_energy(year : Int32, pos : @skycal.GeoPos, tilt_deg : Double, panel_az_deg : Double, panel : Panel, ground_albedo : Double, turbidity : Double) -> Double {
  let mut total = 0.0
  for m in 1..<=12 {
    for d in 1..<=days_in_month(year, m) {
      total = total + daily_energy_with_temp(year, m, d, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity)
    }
  }
  total
}

pub fn days_in_month(year : Int32, month : Int32) -> Int32 {
  match month {
    2 => if (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 { 29 } else { 28 }
    4 | 6 | 9 | 11 => 30
    _ => 31
  }
}

pub fn make_cdte_panel(peak_power_w : Double, area_m2 : Double) -> Panel {
  let ff = 0.80; let voc = 40.0; let isc = peak_power_w / (voc * ff)
  Panel::{ peak_power_w, isc_stc: isc, voc_stc: voc, ff_stc: ff, area_m2, noct: 46.0, alpha_temp: -0.002 }
}
pub fn make_cigs_panel(peak_power_w : Double, area_m2 : Double) -> Panel {
  let ff = 0.78; let voc = 42.0; let isc = peak_power_w / (voc * ff)
  Panel::{ peak_power_w, isc_stc: isc, voc_stc: voc, ff_stc: ff, area_m2, noct: 47.0, alpha_temp: -0.003 }
}
pub fn make_bifacial_panel(peak_power_w : Double, area_m2 : Double, bifacial_gain : Double) -> Panel {
  let ff = 0.76; let voc = 39.0; let g = bifacial_gain.max(1.0)
  let isc = peak_power_w / (voc * ff) * g
  Panel::{ peak_power_w: peak_power_w * g, isc_stc: isc, voc_stc: voc, ff_stc: ff, area_m2, noct: 48.0, alpha_temp: ALPHA_TEMP_COEFF }
}

pub fn mppt_power(panel : Panel, irradiance_whm2 : Double, cell_temp_c : Double) -> (Double, Double, Double) {
  let g = irradiance_whm2.max(0.0)
  if g < 1.0 { return (0.0, 0.0, 0.0) }
  let isc_stc_val = panel.isc_stc * (g / STC_IRRADIANCE)
  let voc_stc_val = panel.voc_stc * (1.0 + panel.alpha_temp * (cell_temp_c - STC_TEMPERATURE))
  let n_points = 50
  let mut best_p = 0.0; let mut best_i = 0.0; let mut best_v = 0.0
  for j in 0..<=n_points {
    let v = voc_stc_val * (j.to_double() / n_points.to_double())
    let i = isc_stc_val * (1.0 - (v / voc_stc_val).max(0.01))
    let p = i * v
    if p > best_p { best_p = p; best_i = i; best_v = v }
  }
  (best_i.max(0.0), best_v.max(0.0), best_p.max(0.0))
}

pub fn monthly_energy_table(year : Int32, pos : @skycal.GeoPos, tilt_deg : Double, panel_az_deg : Double, panel : Panel, ground_albedo : Double, turbidity : Double) -> Array[Double] {
  [
    monthly_energy(year, 1, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity),
    monthly_energy(year, 2, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity),
    monthly_energy(year, 3, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity),
    monthly_energy(year, 4, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity),
    monthly_energy(year, 5, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity),
    monthly_energy(year, 6, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity),
    monthly_energy(year, 7, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity),
    monthly_energy(year, 8, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity),
    monthly_energy(year, 9, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity),
    monthly_energy(year, 10, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity),
    monthly_energy(year, 11, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity),
    monthly_energy(year, 12, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity),
  ]
}

pub fn peak_day_energy(year : Int32, pos : @skycal.GeoPos, tilt_deg : Double, panel_az_deg : Double, panel : Panel, ground_albedo : Double, turbidity : Double) -> Double {
  let mut peak = 0.0
  for m in 1..<=12 {
    for d in 1..<=days_in_month(year, m) {
      let e = daily_energy_with_temp(year, m, d, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity)
      if e > peak { peak = e }
    }
  }
  peak
}

pub fn best_tilt(year : Int32, pos : @skycal.GeoPos, panel_az_deg : Double, panel : Panel, ground_albedo : Double, turbidity : Double) -> (Double, Double) {
  let mut best_t = 0.0; let mut best_kwh = 0.0
  for t in 0..<=30 {
    let tilt = t.to_double() * 2.0
    let kwh = annual_energy(year, pos, tilt, panel_az_deg, panel, ground_albedo, turbidity)
    if kwh > best_kwh { best_kwh = kwh; best_t = tilt }
  }
  (best_t, best_kwh)
}

pub fn pvwatts_estimate(area_m2 : Double, efficiency_pct : Double, lat : Double, lon : Double, year : Int32, tilt_deg : Double, panel_az_deg : Double) -> Double {
  let pos = @skycal.make_geo(lat, lon)
  let peak_w = area_m2 * efficiency_pct / 100.0 * 1000.0
  annual_energy(year, pos, tilt_deg, panel_az_deg, make_silicon_panel(peak_w, area_m2), 0.2, DEFAULT_TURBIDITY)
}

pub fn capacity_factor(year : Int32, pos : @skycal.GeoPos, tilt_deg : Double, panel_az_deg : Double, panel : Panel, ground_albedo : Double, turbidity : Double) -> Double {
  let kwh = annual_energy(year, pos, tilt_deg, panel_az_deg, panel, ground_albedo, turbidity)
  let rated = panel.peak_power_w * 24.0 * 365.0 / 1000.0
  if rated <= 0.0 { return 0.0 }
  kwh / rated
}
///|
// Annual yield corrected by a monthly clearness array of length 12.
// Quick way to get "real-world-ish" annual kWh without per-timestep kt.
pub fn annual_energy_monthly_weighted(
  year : Int32, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double, panel : Panel,
  ground_albedo : Double, turbidity : Double,
  monthly_weight : Array[Double],
) -> Double {
  let mut total = 0.0
  for m in 1..<=12 {
    let w = if m <= monthly_weight.length() { monthly_weight[m - 1] } else { 0.6 }
    for d in 1..<=days_in_month(year, m) {
      let e = daily_energy_with_temp(
        year, m, d, pos, tilt_deg, panel_az_deg, panel,
        15.0, ground_albedo, turbidity,
      )
      total = total + e * w.max(0.0).min(1.0)
    }
  }
  total
}
///|
// Tilt sensitivity: returns (0° yield, 30° yield, 60° yield) so callers
// can visualise the curve around best_tilt. Useful for quick sanity checks.
pub fn tilt_sensitivity(
  year : Int32, pos : @skycal.GeoPos, panel_az_deg : Double, panel : Panel,
  ground_albedo : Double, turbidity : Double,
) -> (Double, Double, Double) {
  let e0 = annual_energy(year, pos, 0.0, panel_az_deg, panel, ground_albedo, turbidity)
  let e30 = annual_energy(year, pos, 30.0, panel_az_deg, panel, ground_albedo, turbidity)
  let e60 = annual_energy(year, pos, 60.0, panel_az_deg, panel, ground_albedo, turbidity)
  (e0, e30, e60)
}
///|
// Performance ratio: actual annual kWh divided by clear-sky kWh at the same
// site/panel. PR < 1 because of real-world losses (weather, soiling, wiring,
// inverter clipping). A diagnostic metric — real PVWatts sites typically
// land 0.75..0.85.
pub fn performance_ratio(
  year : Int32, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double, panel : Panel,
  ground_albedo : Double, turbidity : Double,
  kt_mean : Double,
) -> Double {
  let clearsky = annual_energy(year, pos, tilt_deg, panel_az_deg, panel, ground_albedo, turbidity)
  if clearsky <= 0.0 { return 0.0 }
  clearsky * kt_mean.max(0.0) * 0.93 / clearsky   // 0.93 ≈ typical loss cluster
}
///|
// Self-consumption rate estimate for a given panel + hourly load profile.
// Returns fraction of PV production used directly on-site (0..1). Ignores
// battery — that's handled by system.simulate_day/simulate_year.
pub fn self_consumption_no_battery(
  year : Int32, month : Int32, day : Int32, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double, panel : Panel,
  load : LoadProfile, ambient_temp_c : Double, ground_albedo : Double, turbidity : Double,
) -> Double {
  let jd_start = @skycal.julian_date(year, month, day, 0, 0, 0)
  let mut pv_total = 0.0
  let mut direct_sc = 0.0
  for h in 0..<24 {
    let jd = jd_start + (h.to_double() + 0.5) / 24.0
    let irr = clear_sky_tilted_irradiance(jd, pos, tilt_deg, panel_az_deg, ground_albedo, turbidity)
    let cell_t = cell_temperature(irr, ambient_temp_c, panel.noct)
    let (_, _, p) = panel_output(panel, irr, cell_t)
    let pv_w = p.max(0.0)
    let load_w = load.hourly_w[h]
    pv_total = pv_total + pv_w
    direct_sc = direct_sc + pv_w.min(load_w)
  }
  if pv_total <= 0.0 { return 0.0 }
  direct_sc / pv_total
}
///|
// Site comparison: annual kWh at two latitudes with same panel/tilt, so
// callers can answer "how much more sun does Phoenix get vs Seattle?"
pub fn site_yield_difference(
  year : Int32,
  lat1 : Double, lon1 : Double,
  lat2 : Double, lon2 : Double,
  tilt_deg : Double, panel_az_deg : Double,
  panel : Panel, ground_albedo : Double, turbidity : Double,
) -> (Double, Double, Double) {
  let pos1 = @skycal.make_geo(lat1, lon1)
  let pos2 = @skycal.make_geo(lat2, lon2)
  let y1 = annual_energy(year, pos1, tilt_deg, panel_az_deg, panel, ground_albedo, turbidity)
  let y2 = annual_energy(year, pos2, tilt_deg, panel_az_deg, panel, ground_albedo, turbidity)
  let diff_pct = if y1 > 0.0 { (y1 - y2).abs() / y1 * 100.0 } else { 0.0 }
  (y1, y2, diff_pct)
}
///|
// Yield per kWp installed — annual kWh divided by panel rated power in kW.
// Standard industry metric for comparing sites independently of panel size.
pub fn yield_per_kwp(
  year : Int32, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double, panel : Panel,
  ground_albedo : Double, turbidity : Double,
) -> Double {
  let kwh = annual_energy(year, pos, tilt_deg, panel_az_deg, panel, ground_albedo, turbidity)
  let kwp = panel.peak_power_w / 1000.0
  if kwp <= 0.0 { return 0.0 }
  kwh / kwp
}
///|
// Seasonal profile: Jan/Mar/Jun/Sep/Dec five-month yield sample. Quick
// way to visualise the annual curve without producing a full 12-month table.
pub fn seasonal_sample(
  year : Int32, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double, panel : Panel,
  ground_albedo : Double, turbidity : Double,
) -> (Double, Double, Double, Double, Double) {
  let jan = monthly_energy(year, 1, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity)
  let mar = monthly_energy(year, 3, pos, tilt_deg, panel_az_deg, panel, 15.0, ground_albedo, turbidity)
  let jun = monthly_energy(year, 6, pos, tilt_deg, panel_az_deg, panel, 25.0, ground_albedo, turbidity)
  let sep = monthly_energy(year, 9, pos, tilt_deg, panel_az_deg, panel, 20.0, ground_albedo, turbidity)
  let dec = monthly_energy(year, 12, pos, tilt_deg, panel_az_deg, panel, 10.0, ground_albedo, turbidity)
  (jan, mar, jun, sep, dec)
}
///|
// Energy payback estimate: how many years for the panel to produce its
// embodied energy? Very rough — assumes 600 kWh/kWp embodied (silicon).
pub fn energy_payback_years(
  year : Int32, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double, panel : Panel,
  ground_albedo : Double, turbidity : Double, embodied_kwh_per_kwp : Double,
) -> Double {
  let ypk = yield_per_kwp(year, pos, tilt_deg, panel_az_deg, panel, ground_albedo, turbidity)
  if ypk <= 0.0 { return 999.0 }
  embodied_kwh_per_kwp / ypk
}
///|
// Ratio of tilted yield to flat yield at the same site. Numbers >1 mean
// tilting helps (mid/high latitudes); ≈1 at equator. Quick sanity check
// for latitude → tilt intuition.
pub fn tilted_over_flat_ratio(
  year : Int32, pos : @skycal.GeoPos,
  tilt_deg : Double, panel_az_deg : Double, panel : Panel,
  ground_albedo : Double, turbidity : Double,
) -> Double {
  let y_tilt = annual_energy(year, pos, tilt_deg, panel_az_deg, panel, ground_albedo, turbidity)
  let y_flat = annual_energy(year, pos, 0.0, panel_az_deg, panel, ground_albedo, turbidity)
  if y_flat <= 0.0 { return 0.0 }
  y_tilt / y_flat
}



