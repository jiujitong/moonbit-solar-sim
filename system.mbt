///|
// PV Array + Battery + Hybrid PV+load system simulation.
pub const PV_WIRING_LOSS : Double = 0.02
pub const INVERTER_EFFICIENCY : Double = 0.96
pub const BATTERY_ROUND_TRIP_EFFICIENCY : Double = 0.85
pub const BATTERY_SELF_DISCHARGE_PER_DAY : Double = 0.001
pub const BATTERY_MIN_SOC : Double = 0.20
pub const BATTERY_MAX_SOC : Double = 0.95
pub const DEFAULT_BATT_VOLTAGE : Double = 48.0

pub struct PVArray {
  panel : Panel
  n_parallel : Int32
  n_series : Int32
  tilt_deg : Double
  panel_az_deg : Double
}
pub fn PVArray::get_total_peak_power(self : PVArray) -> Double {
  self.panel.peak_power_w * self.n_parallel.to_double() * self.n_series.to_double()
}
pub fn PVArray::get_peak_current(self : PVArray) -> Double { self.panel.isc_stc * self.n_parallel.to_double() }
pub fn PVArray::get_peak_voltage(self : PVArray) -> Double { self.panel.voc_stc * self.n_series.to_double() }

pub fn make_pv_array(panel : Panel, n_series : Int32, n_parallel : Int32, tilt_deg : Double, panel_az_deg : Double) -> PVArray {
  PVArray::{ panel, n_parallel, n_series, tilt_deg, panel_az_deg }
}
pub fn make_residential_array() -> PVArray {
  make_pv_array(make_silicon_panel(300.0, 2.0), 10, 2, 30.0, 0.0)
}

pub fn array_dc_output(arr : PVArray, irradiance_whm2 : Double, cell_temp_c : Double) -> (Double, Double, Double) {
  let (i1, v1, p1) = mppt_power(arr.panel, irradiance_whm2, cell_temp_c)
  let i_total = i1 * arr.n_parallel.to_double()
  let v_total = v1 * arr.n_series.to_double()
  let p_total = p1 * arr.n_parallel.to_double() * arr.n_series.to_double()
  (i_total, v_total, p_total.max(0.0))
}
pub fn array_ac_power(arr : PVArray, irradiance_whm2 : Double, cell_temp_c : Double) -> Double {
  let (_, _, p_dc) = array_dc_output(arr, irradiance_whm2, cell_temp_c)
  p_dc * (1.0 - PV_WIRING_LOSS) * INVERTER_EFFICIENCY
}

pub enum BatteryChemistry {
  LeadAcid
  LithiumIon
}

pub struct Battery {
  total_capacity_wh : Double
  nominal_voltage_v : Double
  round_trip_eff : Double
  self_discharge_per_day : Double
  min_soc : Double
  max_soc : Double
  current_soc : Double
}
pub fn Battery::get_available_wh(self : Battery) -> Double {
  self.total_capacity_wh * self.current_soc - self.total_capacity_wh * self.min_soc
}
pub fn Battery::get_soc(self : Battery) -> Double { self.current_soc }

fn _battery_with_soc(b : Battery, new_soc : Double) -> Battery {
  Battery::{
    total_capacity_wh: b.total_capacity_wh,
    nominal_voltage_v: b.nominal_voltage_v,
    round_trip_eff: b.round_trip_eff,
    self_discharge_per_day: b.self_discharge_per_day,
    min_soc: b.min_soc,
    max_soc: b.max_soc,
    current_soc: new_soc,
  }
}

pub fn make_battery(capacity_kwh : Double, chemistry : BatteryChemistry, voltage_v : Double) -> Battery {
  let eff = match chemistry {
    LeadAcid => BATTERY_ROUND_TRIP_EFFICIENCY
    LithiumIon => 0.95
  }
  let sd = match chemistry {
    LeadAcid => 0.001
    LithiumIon => 0.0003
  }
  let min_s = match chemistry {
    LeadAcid => 0.20
    LithiumIon => 0.10
  }
  Battery::{
    total_capacity_wh: capacity_kwh * 1000.0,
    nominal_voltage_v: voltage_v,
    round_trip_eff: eff,
    self_discharge_per_day: sd,
    min_soc: min_s,
    max_soc: BATTERY_MAX_SOC,
    current_soc: min_s.max(0.5),
  }
}
pub fn make_lead_acid_battery(capacity_kwh : Double, voltage_v : Double) -> Battery { make_battery(capacity_kwh, LeadAcid, voltage_v) }
pub fn make_lithium_ion_battery(capacity_kwh : Double, voltage_v : Double) -> Battery { make_battery(capacity_kwh, LithiumIon, voltage_v) }
pub fn make_residential_battery() -> Battery { make_battery(10.0, LithiumIon, DEFAULT_BATT_VOLTAGE) }

pub fn battery_charge(bat : Battery, energy_wh : Double) -> (Battery, Double) {
  let room = bat.total_capacity_wh * (bat.max_soc - bat.current_soc)
  let effective = (energy_wh * bat.round_trip_eff).min(room.max(0.0))
  let new_soc = (bat.current_soc + effective / bat.total_capacity_wh).min(bat.max_soc)
  (_battery_with_soc(bat, new_soc), effective)
}
pub fn battery_discharge(bat : Battery, energy_wh : Double) -> (Battery, Double) {
  let available = bat.get_available_wh()
  let used = (energy_wh / bat.round_trip_eff).min(available.max(0.0))
  let new_soc = (bat.current_soc - used / bat.total_capacity_wh).max(bat.min_soc)
  (_battery_with_soc(bat, new_soc), used * bat.round_trip_eff)
}
pub fn battery_self_discharge(bat : Battery) -> Battery {
  _battery_with_soc(bat, (bat.current_soc * (1.0 - bat.self_discharge_per_day)).max(bat.min_soc))
}

pub struct LoadProfile { hourly_w : Array[Double] }
pub fn LoadProfile::get_hourly_w(self : LoadProfile) -> Array[Double] { self.hourly_w }
pub fn LoadProfile::get_daily_energy_kwh(self : LoadProfile) -> Double {
  let mut s = 0.0
  for w in self.hourly_w { s = s + w }
  s / 1000.0
}
pub fn make_residential_load() -> LoadProfile {
  LoadProfile::{ hourly_w: [
    300.0, 250.0, 240.0, 240.0, 250.0, 400.0,
    800.0, 900.0, 750.0, 350.0, 320.0, 330.0,
    320.0, 330.0, 340.0, 400.0, 600.0, 900.0,
    1200.0, 1400.0, 1100.0, 700.0, 500.0, 350.0,
  ] }
}
pub fn make_flat_load(watts : Double) -> LoadProfile {
  LoadProfile::{ hourly_w: [
    watts, watts, watts, watts, watts, watts, watts, watts,
    watts, watts, watts, watts, watts, watts, watts, watts,
    watts, watts, watts, watts, watts, watts, watts, watts,
  ] }
}

pub fn hybrid_hour_step(pv_ac_w : Double, load_w : Double, bat : Battery) -> (Battery, Double, Double) {
  let net_ac = pv_ac_w - load_w
  let surplus_wh = net_ac.max(0.0)
  let deficit_wh = (-net_ac).max(0.0)
  let (bat2, charged) = battery_charge(bat, surplus_wh)
  let export_wh = (surplus_wh - charged).max(0.0)
  let (bat3, delivered) = battery_discharge(bat2, deficit_wh)
  let shortfall_wh = (deficit_wh - delivered).max(0.0)
  (bat3, export_wh, shortfall_wh)
}

pub struct DailyHybridReport {
  total_pv_kwh : Double
  total_load_kwh : Double
  self_consumed_kwh : Double
  total_export_kwh : Double
  total_shortfall_kwh : Double
  battery_start_soc : Double
  battery_end_soc : Double
  battery_min_soc : Double
  battery_max_soc : Double
  autonomy_hours : Double
}
pub fn DailyHybridReport::get_autonomy_hours(self : DailyHybridReport) -> Double { self.autonomy_hours }
pub fn DailyHybridReport::get_export_kwh(self : DailyHybridReport) -> Double { self.total_export_kwh }
pub fn DailyHybridReport::get_shortfall_kwh(self : DailyHybridReport) -> Double { self.total_shortfall_kwh }
pub fn DailyHybridReport::get_self_consumption_rate(self : DailyHybridReport) -> Double {
  if self.total_pv_kwh <= 0.0 { return 0.0 }
  self.self_consumed_kwh / self.total_pv_kwh
}
pub fn DailyHybridReport::get_load_coverage(self : DailyHybridReport) -> Double {
  if self.total_load_kwh <= 0.0 { return 0.0 }
  (self.total_load_kwh - self.total_shortfall_kwh) / self.total_load_kwh
}

pub fn simulate_day(
  year : Int32, month : Int32, day : Int32, pos : @skycal.GeoPos,
  arr : PVArray, bat : Battery, load : LoadProfile,
  ambient_temp_c : Double, ground_albedo : Double, turbidity : Double, kt : Double,
) -> DailyHybridReport {
  let jd_start = @skycal.julian_date(year, month, day, 0, 0, 0)
  let soc_start = bat.current_soc
  let mut soc_min = soc_start
  let mut soc_max = soc_start
  let mut b = bat
  let mut total_pv = 0.0
  let mut total_load = 0.0
  let mut total_sc = 0.0
  let mut total_exp = 0.0
  let mut total_short = 0.0
  let mut autonomy_hrs = 0.0
  for h in 0..<24 {
    let jd = jd_start + (h.to_double() + 0.5) / 24.0
    let irr = weather_corrected_tilted_irradiance(
      jd, pos, arr.tilt_deg, arr.panel_az_deg, ground_albedo, turbidity, kt,
    )
    let cell_t = cell_temperature(irr, ambient_temp_c, arr.panel.noct)
    let pv_w = array_ac_power(arr, irr, cell_t)
    let load_w = load.hourly_w[h]
    total_pv = total_pv + pv_w
    total_load = total_load + load_w
    let (b2, exp, shortfall) = hybrid_hour_step(pv_w, load_w, b)
    b = b2
    total_exp = total_exp + exp
    total_short = total_short + shortfall
    let direct = pv_w.min(load_w)
    let bat_for_load = (load_w - direct).max(0.0) - shortfall
    total_sc = total_sc + direct + bat_for_load.max(0.0)
    if shortfall < 0.1 { autonomy_hrs = autonomy_hrs + 1.0 }
    soc_min = soc_min.min(b.current_soc)
    soc_max = soc_max.max(b.current_soc)
  }
  let b_end = battery_self_discharge(b)
  DailyHybridReport::{
    total_pv_kwh: total_pv / 1000.0,
    total_load_kwh: total_load / 1000.0,
    self_consumed_kwh: total_sc / 1000.0,
    total_export_kwh: total_exp / 1000.0,
    total_shortfall_kwh: total_short / 1000.0,
    battery_start_soc: soc_start,
    battery_end_soc: b_end.current_soc,
    battery_min_soc: soc_min,
    battery_max_soc: soc_max,
    autonomy_hours: autonomy_hrs,
  }
}

pub struct AnnualHybridSummary {
  total_pv_kwh : Double
  total_load_kwh : Double
  total_export_kwh : Double
  total_shortfall_kwh : Double
  avg_self_consumption_rate : Double
  avg_load_coverage : Double
  yearly_autonomy_hours : Double
}
pub fn AnnualHybridSummary::get_pv_kwh(self : AnnualHybridSummary) -> Double { self.total_pv_kwh }
pub fn AnnualHybridSummary::get_shortfall_kwh(self : AnnualHybridSummary) -> Double { self.total_shortfall_kwh }
pub fn AnnualHybridSummary::get_load_coverage(self : AnnualHybridSummary) -> Double {
  if self.total_load_kwh <= 0.0 { return 0.0 }
  (self.total_load_kwh - self.total_shortfall_kwh) / self.total_load_kwh
}

pub fn simulate_year_hybrid(
  year : Int32, pos : @skycal.GeoPos, arr : PVArray, bat : Battery, load : LoadProfile,
  ambient_temp_c : Double, ground_albedo : Double, turbidity : Double, kt_forcing : Double,
) -> AnnualHybridSummary {
  let mut b = bat
  let mut total_pv = 0.0
  let mut total_load = 0.0
  let mut total_exp = 0.0
  let mut total_short = 0.0
  let mut total_sc_rate = 0.0
  let mut total_coverage = 0.0
  let mut autonomy_hrs = 0.0
  let mut n_days = 0.0
  for m in 1..<=12 {
    for d in 1..<=days_in_month_public(year, m) {
      let rep = simulate_day(
        year, m, d, pos, arr, b, load,
        ambient_temp_c, ground_albedo, turbidity, kt_forcing,
      )
      b = _battery_with_soc(b, rep.battery_end_soc)
      total_pv = total_pv + rep.total_pv_kwh
      total_load = total_load + rep.total_load_kwh
      total_exp = total_exp + rep.total_export_kwh
      total_short = total_short + rep.total_shortfall_kwh
      total_sc_rate = total_sc_rate + rep.get_self_consumption_rate()
      total_coverage = total_coverage + rep.get_load_coverage()
      autonomy_hrs = autonomy_hrs + rep.autonomy_hours
      n_days = n_days + 1.0
    }
  }
  AnnualHybridSummary::{
    total_pv_kwh: total_pv,
    total_load_kwh: total_load,
    total_export_kwh: total_exp,
    total_shortfall_kwh: total_short,
    avg_self_consumption_rate: total_sc_rate / n_days.max(1.0),
    avg_load_coverage: total_coverage / n_days.max(1.0),
    yearly_autonomy_hours: autonomy_hrs,
  }
}

///|
// Sizing: how many kWh of battery do I need for N days of backup at a
// given load fraction? Assumes half-autonomy on day 1 (PV still helps) and
// zero-PV full-autonomy on subsequent days (worst-case winter outage).
pub fn battery_for_outage(
  daily_load_kwh : Double,
  backup_days : Int32,
  depth_of_discharge : Double,
  chemistry : BatteryChemistry,
) -> Double {
  let usable = daily_load_kwh * backup_days.to_double() * depth_of_discharge
  let inv_eff = match chemistry {
    LeadAcid => 1.0 / BATTERY_ROUND_TRIP_EFFICIENCY
    LithiumIon => 1.0 / 0.95
  }
  usable * inv_eff * 1.25
}
///|
pub fn surplus_hours_per_day(
  year : Int32, month : Int32, day : Int32, pos : @skycal.GeoPos,
  arr : PVArray, load : LoadProfile, ground_albedo : Double, turbidity : Double, kt : Double,
) -> Int32 {
  let jd_start = @skycal.julian_date(year, month, day, 0, 0, 0)
  let mut surplus = 0
  for h in 0..<24 {
    let jd = jd_start + (h.to_double() + 0.5) / 24.0
    let irr = weather_corrected_tilted_irradiance(
      jd, pos, arr.tilt_deg, arr.panel_az_deg, ground_albedo, turbidity, kt,
    )
    let cell_t = cell_temperature(irr, 25.0, arr.panel.noct)
    let pv_w = array_ac_power(arr, irr, cell_t)
    let load_w = load.hourly_w[h]
    if pv_w > load_w { surplus = surplus + 1 }
  }
  surplus
}
///|
// Summer/winter energy ratio for the site+array. Numbers >3 mean big seasonal
// swing — need more winter reserve; <1.5 means nearly flat output.
pub fn summer_winter_ratio(
  year : Int32, pos : @skycal.GeoPos, arr : PVArray, load : LoadProfile,
  ground_albedo : Double, turbidity : Double, kt : Double,
) -> Double {
  let mut summer = 0.0
  let mut winter = 0.0
  // June 21 vs Dec 21
  let rep_s = simulate_day(year, 6, 21, pos, arr, make_residential_battery(), load, 25.0, ground_albedo, turbidity, kt)
  summer = rep_s.total_pv_kwh
  let rep_w = simulate_day(year, 12, 21, pos, arr, make_residential_battery(), load, 0.0, ground_albedo, turbidity, kt)
  winter = rep_w.total_pv_kwh
  if winter <= 0.1 { return 999.0 }
  summer / winter
}
///|
// Net-metering report: summarises annual production, self-consumption,
// export and grid import in one tuple. Callers typically print this out.
pub fn net_metering_summary(
  year : Int32, pos : @skycal.GeoPos, arr : PVArray, bat : Battery, load : LoadProfile,
  ground_albedo : Double, turbidity : Double, kt : Double,
) -> (Double, Double, Double, Double) {
  let summary = simulate_year_hybrid(
    year, pos, arr, bat, load, 15.0, ground_albedo, turbidity, kt,
  )
  let production = summary.total_pv_kwh
  let consumption = summary.total_load_kwh
  let export = summary.total_export_kwh
  let import_grid = summary.total_shortfall_kwh
  (production, consumption, export, import_grid)
}
///|
// Annual grid export ratio: kWh exported / kWh produced. 0% = self-consume
// everything; 100% = every drop goes back to grid. Useful for net-metering
// studies. Calls simulate_year_hybrid internally.
pub fn annual_export_ratio(
  year : Int32, pos : @skycal.GeoPos, arr : PVArray, bat : Battery, load : LoadProfile,
  ground_albedo : Double, turbidity : Double, kt : Double,
) -> Double {
  let summary = simulate_year_hybrid(
    year, pos, arr, bat, load, 15.0, ground_albedo, turbidity, kt,
  )
  if summary.total_pv_kwh <= 0.0 { return 0.0 }
  summary.total_export_kwh / summary.total_pv_kwh
}
///|
// Grid demand reduction factor: PV+cover off what fraction of total load
// annually? Different from load_coverage which includes battery; this is
// purely PV-direct-cover. 0% = no reduction; 100% = PV covers everything.
pub fn annual_pv_direct_cover(
  year : Int32, pos : @skycal.GeoPos, arr : PVArray, load : LoadProfile,
  ambient_temp_c : Double, ground_albedo : Double, turbidity : Double, kt : Double,
) -> Double {
  let jd_start = @skycal.julian_date(year, 1, 1, 0, 0, 0)
  let mut total_load = 0.0
  let mut pv_direct = 0.0
  let mut day_jd = jd_start
  for _d in 0..<365 {
    for h in 0..<24 {
      let jd = day_jd + (h.to_double() + 0.5) / 24.0
      let irr = weather_corrected_tilted_irradiance(
        jd, pos, arr.tilt_deg, arr.panel_az_deg, ground_albedo, turbidity, kt,
      )
      let cell_t = cell_temperature(irr, ambient_temp_c, arr.panel.noct)
      let pv_w = array_ac_power(arr, irr, cell_t)
      let load_w = load.hourly_w[h]
      pv_direct = pv_direct + pv_w.min(load_w)
      total_load = total_load + load_w
    }
    day_jd = day_jd + 1.0
  }
  if total_load <= 0.0 { return 0.0 }
  pv_direct / total_load
}
///|
pub fn minimum_battery_for_autonomy(
  year : Int32, pos : @skycal.GeoPos, arr : PVArray, load : LoadProfile,
  target_coverage : Double, kt_forcing : Double,
) -> Double {
  let mut lo_kwh = 0.5
  let mut hi_kwh = 100.0
  for _iter in 0..<12 {
    let mid_kwh = (lo_kwh + hi_kwh) / 2.0
    let bat = make_lithium_ion_battery(mid_kwh, DEFAULT_BATT_VOLTAGE)
    let summary = simulate_year_hybrid(
      year, pos, arr, bat, load, 15.0, 0.2, DEFAULT_TURBIDITY, kt_forcing,
    )
    if summary.get_load_coverage() >= target_coverage { hi_kwh = mid_kwh } else { lo_kwh = mid_kwh }
  }
  hi_kwh
}
///|
// Quick estimate: how many days can the array+battery run a constant load
// with no grid input? Rough check for off-grid viability.
pub fn offgrid_days_estimate(
  arr : PVArray, bat_capacity_kwh : Double, daily_load_kwh : Double,
  cloudy_days_multiplier : Double,
) -> Double {
  let pv_daily_kwh = arr.get_total_peak_power() / 1000.0 * cloudy_days_multiplier
  let usable = bat_capacity_kwh * 0.8 * bat_capacity_kwh.min(100.0) / 100.0
  (bat_capacity_kwh / daily_load_kwh) + (pv_daily_kwh / daily_load_kwh) * 100.0
}
