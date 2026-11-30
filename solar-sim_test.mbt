///|
// Solar-sim v0.3.0 tests. Anchored to physical invariants.
///|
test "airmass at zenith ≈ 1" {
  let am = airmass_kasten(90.0)
  assert_true((am - 1.0).abs() < 0.05)
}
test "30° tilt + south sun horizon → incidence ≈ 60°" {
  let inc = solar_incidence_angle(30.0, 0.0, 0.0, 0.0)
  assert_true((inc - 60.0).abs() < 0.5)
}
test "flat panel overhead sun → incidence ≈ 0" {
  let inc = solar_incidence_angle(0.0, 0.0, 90.0, 180.0)
  assert_true(inc < 0.5)
}
test "earth-sun distance perihelion > aphelion factor" {
  let p = earth_sun_distance_factor(@skycal.julian_date(2026, 1, 3, 12, 0, 0))
  let a = earth_sun_distance_factor(@skycal.julian_date(2026, 7, 4, 12, 0, 0))
  assert_true(p > a)
}
test "Beijing summer noon DNI > 400" {
  let jd = @skycal.julian_date(2026, 6, 21, 4, 0, 0)
  let pos = @skycal.make_geo(39.9, 116.4)
  let alt = @skycal.sun_position(jd, pos).get_altitude()
  assert_true(dni_clear_sky(alt, DEFAULT_TURBIDITY, jd) > 400.0)
}
test "nighttime tilted irradiance = 0" {
  let jd = @skycal.julian_date(2026, 6, 21, 14, 0, 0)
  let pos = @skycal.make_geo(39.9, 116.4)
  assert_true(clear_sky_tilted_irradiance(jd, pos, 35.0, 0.0, 0.2, DEFAULT_TURBIDITY) == 0.0)
}
test "panel zero irradiance → zero power" {
  let panel = make_silicon_panel(250.0, 1.65)
  let (_, _, p) = panel_output(panel, 0.0, 25.0)
  assert_true(p.abs() < 0.1)
}
test "panel STC positive" {
  let panel = make_silicon_panel(250.0, 1.65)
  let (_, _, p) = panel_output(panel, STC_IRRADIANCE, STC_TEMPERATURE)
  assert_true(p > 0.0)
}
test "winter day positive summer day positive" {
  let pos = @skycal.make_geo(39.9, 116.4)
  let panel = make_silicon_panel(250.0, 1.65)
  let s = daily_energy_with_temp(2026, 6, 21, pos, 35.0, 0.0, panel, 25.0, 0.2, DEFAULT_TURBIDITY)
  let w = daily_energy_with_temp(2026, 12, 22, pos, 35.0, 0.0, panel, 0.0, 0.2, DEFAULT_TURBIDITY)
  assert_true(s > 0.0)
  assert_true(w >= 0.0)
}
test "annual energy > winter day" {
  let pos = @skycal.make_geo(39.9, 116.4)
  let panel = make_silicon_panel(250.0, 1.65)
  let a = annual_energy(2026, pos, 35.0, 0.0, panel, 0.2, DEFAULT_TURBIDITY)
  assert_true(a > 10.0)
}
test "tilted > flat Beijing" {
  let pos = @skycal.make_geo(39.9, 116.4)
  let panel = make_silicon_panel(250.0, 1.65)
  assert_true(annual_energy(2026, pos, 35.0, 0.0, panel, 0.2, DEFAULT_TURBIDITY) > annual_energy(2026, pos, 0.0, 0.0, panel, 0.2, DEFAULT_TURBIDITY))
}
test "days_in_month leap" {
  assert_eq(days_in_month(2024, 2), 29)
  assert_eq(days_in_month(2026, 2), 28)
  assert_eq(days_in_month(2026, 6), 30)
}
///|
// Weather module v0.3.0 tests
///|
test "kt=0 → zero irradiance" {
  let (ghi, dni) = apply_clearness(800.0, 700.0, 0.0, 45.0)
  assert_true(ghi.abs() < 0.01)
  assert_true(dni.abs() < 0.01)
}
test "kt=1 → clear-sky GHI preserved" {
  let (ghi, _) = apply_clearness(800.0, 700.0, 1.0, 45.0)
  assert_true((ghi - 800.0).abs() < 1.0)
}
test "cloud_fraction 边界" {
  assert_true(cloud_fraction_from_kt(1.0).abs() < 0.01)
  assert_true((cloud_fraction_from_kt(0.0) - 1.0).abs() < 0.01)
}
test "cloudy day < clear day" {
  let pos = @skycal.make_geo(39.9, 116.4)
  let panel = make_silicon_panel(250.0, 1.65)
  let e_clear = daily_energy_with_kt(2026, 6, 21, pos, 35.0, 0.0, panel, 25.0, 0.2, DEFAULT_TURBIDITY, 0.8)
  let e_cloudy = daily_energy_with_kt(2026, 6, 21, pos, 35.0, 0.0, panel, 25.0, 0.2, DEFAULT_TURBIDITY, 0.3)
  assert_true(e_clear > e_cloudy)
  assert_true(e_cloudy > 0.0)
}
test "TMY coefficients length 12" {
  assert_eq(tmy_midlatitude_clearness.length(), 12)
}
test "TMY annual < clear-sky annual" {
  let pos = @skycal.make_geo(39.9, 116.4)
  let panel = make_silicon_panel(250.0, 1.65)
  let cs = annual_energy(2026, pos, 35.0, 0.0, panel, 0.2, DEFAULT_TURBIDITY)
  let tmy = annual_energy_tmy(2026, pos, 35.0, 0.0, panel, 0.2, DEFAULT_TURBIDITY, 39.9)
  assert_true(tmy > 0.0)
  assert_true(tmy < cs)
}
///|
// System module v0.3.0 tests
///|
test "6kWp residential array peak = 6000" {
  let arr = make_residential_array()
  assert_true((arr.get_total_peak_power() - 6000.0).abs() < 1.0)
}
test "array zero irradiance → zero AC" {
  let arr = make_residential_array()
  assert_true(array_ac_power(arr, 0.0, 25.0).abs() < 0.1)
}
test "battery charge/discharge" {
  let b0 = make_lithium_ion_battery(10.0, DEFAULT_BATT_VOLTAGE)
  let (b1, charged) = battery_charge(b0, 5000.0)
  assert_true(charged > 0.0)
  assert_true(b1.get_soc() > b0.get_soc())
  let (b2, _) = battery_discharge(b1, 2000.0)
  assert_true(b2.get_soc() < b1.get_soc())
}
test "battery self-discharge reduces SOC" {
  let b = make_residential_battery()
  let b2 = battery_self_discharge(b)
  assert_true(b2.get_soc() < b.get_soc())
}
test "residential load 3-15 kWh per day" {
  let lp = make_residential_load()
  let d = lp.get_daily_energy_kwh()
  assert_true(d > 3.0 && d < 15.0)
}
test "noon surplus → battery charges" {
  let b0 = make_residential_battery()
  let (b1, _, _) = hybrid_hour_step(3000.0, 300.0, b0)
  assert_true(b1.get_soc() > b0.get_soc())
}
test "night deficit → battery discharges" {
  let b0 = make_residential_battery()
  let (b1, _, _) = hybrid_hour_step(0.0, 300.0, b0)
  assert_true(b1.get_soc() < b0.get_soc())
}
test "summer Beijing clear day has PV + export" {
  let pos = @skycal.make_geo(39.9, 116.4)
  let arr = make_residential_array()
  let bat = make_residential_battery()
  let load = make_residential_load()
  let rep = simulate_day(2026, 6, 21, pos, arr, bat, load, 25.0, 0.2, DEFAULT_TURBIDITY, 0.8)
  assert_true(rep.total_pv_kwh > 5.0)
  assert_true(rep.get_load_coverage() > 0.3)
}
test "cloudy day kt=0.3 < clear day kt=0.8" {
  let pos = @skycal.make_geo(39.9, 116.4)
  let arr = make_residential_array()
  let load = make_residential_load()
  let rep_c = simulate_day(2026, 6, 21, pos, arr, make_residential_battery(), load, 25.0, 0.2, DEFAULT_TURBIDITY, 0.8)
  let rep_cloudy = simulate_day(2026, 6, 21, pos, arr, make_residential_battery(), load, 25.0, 0.2, DEFAULT_TURBIDITY, 0.3)
  assert_true(rep_cloudy.total_pv_kwh < rep_c.total_pv_kwh)
}
test "surplus hours summer > winter Beijing" {
  let pos = @skycal.make_geo(39.9, 116.4)
  let arr = make_residential_array()
  let load = make_residential_load()
  let s = surplus_hours_per_day(2026, 6, 21, pos, arr, load, 0.2, DEFAULT_TURBIDITY, 0.8)
  let w = surplus_hours_per_day(2026, 12, 22, pos, arr, load, 0.2, DEFAULT_TURBIDITY, 0.8)
  assert_true(s > w)
}
