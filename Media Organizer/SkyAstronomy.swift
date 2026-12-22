//
//  SkyAstronomy.swift
//  Media Organizer
//
//  Where the sun and the moon really are in the sky, and the moon's real phase, worked out on this Mac
//  from the date and a place. The place comes from the time zone (the main city of that zone), so
//  nothing asks for your location and nothing goes online. The sun follows the NOAA solar position
//  method; the moon follows the Schlyter low precision method, good to a degree or two, which is far
//  finer than an icon can show.
//

import Foundation

enum SkyAstronomy {
    /// Height above the horizon and compass bearing (0 north, 90 east, 180 south, 270 west), in degrees.
    struct Position { let altitude: Double, azimuth: Double }

    private static func rad(_ d: Double) -> Double { d * .pi / 180 }
    private static func deg(_ r: Double) -> Double { r * 180 / .pi }
    private static func wrap(_ d: Double) -> Double { let m = d.truncatingRemainder(dividingBy: 360); return m < 0 ? m + 360 : m }

    private static func julianDay(_ date: Date) -> Double { date.timeIntervalSince1970 / 86_400 + 2_440_587.5 }

    /// Sun and moon directions on the celestial sphere before they are placed over a viewer.
    private struct Body { let rightAscension: Double, declination: Double, distance: Double, longitude: Double }

    private static func sunBody(_ jd: Double) -> Body {
        let t = (jd - 2_451_545) / 36_525
        let l0 = wrap(280.46646 + t * (36_000.76983 + t * 0.0003032))
        let m = rad(wrap(357.52911 + t * (35_999.05029 - 0.0001537 * t)))
        let c = sin(m) * (1.914602 - t * (0.004817 + 0.000014 * t)) + sin(2 * m) * (0.019993 - 0.000101 * t) + sin(3 * m) * 0.000289
        let trueLongitude = l0 + c
        let omega = rad(125.04 - 1934.136 * t)
        let lambda = rad(trueLongitude - 0.00569 - 0.00478 * sin(omega))
        let eps0 = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
        let eps = rad(eps0 + 0.00256 * cos(omega))
        let ra = atan2(cos(eps) * sin(lambda), cos(lambda))
        let dec = asin(sin(eps) * sin(lambda))
        return Body(rightAscension: ra, declination: dec, distance: 23_455, longitude: wrap(deg(lambda)))
    }

    private static func moonBody(_ jd: Double) -> Body {
        let d = jd - 2_451_543.5
        let n = wrap(125.1228 - 0.0529538083 * d), inc = 5.1454, w = wrap(318.0634 + 0.1643573223 * d)
        let a = 60.2666, e = 0.0549, m = wrap(115.3654 + 13.0649929509 * d)
        let mr = rad(m)
        let eccentric = mr + e * sin(mr) * (1 + e * cos(mr))
        let xv = a * (cos(eccentric) - e), yv = a * sqrt(1 - e * e) * sin(eccentric)
        let v = atan2(yv, xv), r = sqrt(xv * xv + yv * yv)
        let nr = rad(n), vw = v + rad(w), ir = rad(inc)
        let xh = r * (cos(nr) * cos(vw) - sin(nr) * sin(vw) * cos(ir))
        let yh = r * (sin(nr) * cos(vw) + cos(nr) * sin(vw) * cos(ir))
        let zh = r * sin(vw) * sin(ir)
        var lon = deg(atan2(yh, xh)), lat = deg(atan2(zh, sqrt(xh * xh + yh * yh)))
        // The largest pulls of the sun on the moon's path.
        let ms = rad(356.0470 + 0.9856002585 * d), ws = 282.9404 + 4.70935e-5 * d
        let lm = m + w + n, ls = deg(ms) + ws
        let dd = rad(lm - ls), f = rad(lm - n), mm = mr
        lon += -1.274 * sin(mm - 2 * dd) + 0.658 * sin(2 * dd) - 0.186 * sin(ms) - 0.059 * sin(2 * mm - 2 * dd)
            - 0.057 * sin(mm - 2 * dd + ms) + 0.053 * sin(mm + 2 * dd) + 0.046 * sin(2 * dd - ms) + 0.041 * sin(mm - ms)
            - 0.035 * sin(dd) - 0.031 * sin(mm + ms) - 0.015 * sin(2 * f - 2 * dd) + 0.011 * sin(mm - 4 * dd)
        lat += -0.173 * sin(f - 2 * dd) - 0.055 * sin(mm - f - 2 * dd) - 0.046 * sin(mm + f - 2 * dd)
            + 0.033 * sin(f + 2 * dd) + 0.017 * sin(2 * mm + f)
        let eps = rad(23.4393 - 3.563e-7 * d)
        let lr = rad(lon), br = rad(lat)
        let x = cos(lr) * cos(br), y = sin(lr) * cos(br) * cos(eps) - sin(br) * sin(eps), z = sin(lr) * cos(br) * sin(eps) + sin(br) * cos(eps)
        return Body(rightAscension: atan2(y, x), declination: atan2(z, sqrt(x * x + y * y)), distance: r, longitude: wrap(lon))
    }

    private static func place(_ body: Body, jd: Double, latitude: Double, longitude: Double, parallax: Bool) -> Position {
        let t = (jd - 2_451_545) / 36_525
        let gmst = wrap(280.46061837 + 360.98564736629 * (jd - 2_451_545) + 0.000387933 * t * t)
        let hourAngle = rad(wrap(gmst + longitude) - deg(body.rightAscension))
        let phi = rad(latitude), dec = body.declination
        var altitude = asin(sin(phi) * sin(dec) + cos(phi) * cos(dec) * cos(hourAngle))
        let southBased = atan2(sin(hourAngle), cos(hourAngle) * sin(phi) - tan(dec) * cos(phi))
        if parallax { altitude -= asin(1 / body.distance) * cos(altitude) }   // the moon is near enough to shift
        return Position(altitude: deg(altitude), azimuth: wrap(deg(southBased) + 180))
    }

    static func sun(at date: Date, latitude: Double, longitude: Double) -> Position {
        let jd = julianDay(date)
        return place(sunBody(jd), jd: jd, latitude: latitude, longitude: longitude, parallax: false)
    }

    static func moon(at date: Date, latitude: Double, longitude: Double) -> Position {
        let jd = julianDay(date)
        return place(moonBody(jd), jd: jd, latitude: latitude, longitude: longitude, parallax: true)
    }

    /// Where a body is along today's pass over the sky: 0 as it rises, 1 as it sets, and its height as a share
    /// of the highest it gets on this pass. Nil while it is below the horizon, or when it never sets or rises
    /// (polar days and nights), where the caller falls back to plain altitude.
    struct Arc { let progress: Double, height: Double }

    static func arc(at date: Date, latitude: Double, longitude: Double,
                    of body: (Date, Double, Double) -> Position) -> Arc? {
        let step: TimeInterval = 600, reach = 144   // ten minute steps, a day each way for long summer days
        func altitude(_ k: Int) -> Double { body(date.addingTimeInterval(Double(k) * step), latitude, longitude).altitude }
        let now = altitude(0)
        guard now > -1 else { return nil }
        var rise = 0, set = 0, top = now
        while rise > -reach, altitude(rise - 1) > -1 { rise -= 1; top = max(top, altitude(rise)) }
        while set < reach, altitude(set + 1) > -1 { set += 1; top = max(top, altitude(set)) }
        guard rise > -reach, set < reach, set > rise else { return nil }
        return Arc(progress: Double(-rise) / Double(set - rise), height: max(now, 0) / max(top, 1))
    }

    /// 0 is a new moon, 0.25 first quarter, 0.5 full, 0.75 last quarter: the moon's angle ahead of the sun.
    static func moonPhase(on date: Date) -> Double {
        let jd = julianDay(date)
        return wrap(moonBody(jd).longitude - sunBody(jd).longitude) / 360
    }

    // MARK: Place from the time zone

    /// The main city of each common time zone, as latitude and longitude. Other zones are placed on the
    /// meridian that matches their clock offset, at a middle latitude on the right side of the equator.
    private static let cities: [String: (Double, Double)] = [
        "America/New_York": (40.7, -74.0), "America/Chicago": (41.9, -87.6), "America/Denver": (39.7, -105.0),
        "America/Los_Angeles": (34.05, -118.2), "America/Phoenix": (33.4, -112.1), "America/Anchorage": (61.2, -149.9),
        "Pacific/Honolulu": (21.3, -157.9), "America/Toronto": (43.7, -79.4), "America/Vancouver": (49.3, -123.1),
        "America/Mexico_City": (19.4, -99.1), "America/Sao_Paulo": (-23.5, -46.6), "America/Argentina/Buenos_Aires": (-34.6, -58.4),
        "America/Bogota": (4.7, -74.1), "America/Lima": (-12.0, -77.0), "America/Santiago": (-33.4, -70.7),
        "Europe/London": (51.5, -0.1), "Europe/Dublin": (53.3, -6.3), "Europe/Paris": (48.9, 2.35), "Europe/Berlin": (52.5, 13.4),
        "Europe/Madrid": (40.4, -3.7), "Europe/Rome": (41.9, 12.5), "Europe/Amsterdam": (52.4, 4.9), "Europe/Stockholm": (59.3, 18.1),
        "Europe/Athens": (38.0, 23.7), "Europe/Istanbul": (41.0, 29.0), "Europe/Moscow": (55.8, 37.6), "Africa/Cairo": (30.0, 31.2),
        "Africa/Lagos": (6.5, 3.4), "Africa/Nairobi": (-1.3, 36.8), "Africa/Johannesburg": (-26.2, 28.0), "Asia/Dubai": (25.2, 55.3),
        "Asia/Tehran": (35.7, 51.4), "Asia/Karachi": (24.9, 67.0), "Asia/Kolkata": (22.6, 88.4), "Asia/Calcutta": (22.6, 88.4),
        "Asia/Dhaka": (23.8, 90.4), "Asia/Bangkok": (13.75, 100.5), "Asia/Jakarta": (-6.2, 106.8), "Asia/Singapore": (1.35, 103.8),
        "Asia/Hong_Kong": (22.3, 114.2), "Asia/Shanghai": (31.2, 121.5), "Asia/Manila": (14.6, 121.0), "Asia/Seoul": (37.6, 127.0),
        "Asia/Tokyo": (35.7, 139.7), "Australia/Sydney": (-33.9, 151.2), "Australia/Melbourne": (-37.8, 145.0),
        "Australia/Brisbane": (-27.5, 153.0), "Australia/Perth": (-32.0, 115.9), "Australia/Adelaide": (-34.9, 138.6),
        "Pacific/Auckland": (-36.85, 174.8)
    ]

    static func place(for zone: TimeZone = .current) -> (latitude: Double, longitude: Double) {
        if let city = cities[zone.identifier] { return (city.0, city.1) }
        let standardSeconds = Double(zone.secondsFromGMT()) - zone.daylightSavingTimeOffset()
        return (isSouthern(zone) ? -30 : 38, standardSeconds / 3600 * 15)
    }

    /// Whether a time zone is south of the equator, for zones missing from the city table.
    static func isSouthern(_ zone: TimeZone = .current) -> Bool {
        let id = zone.identifier
        let prefixes = ["Australia/", "Antarctica/", "Pacific/Auckland", "Pacific/Fiji", "Pacific/Tongatapu", "Pacific/Apia",
                        "America/Sao_Paulo", "America/Argentina/", "America/Santiago", "America/Lima", "America/La_Paz",
                        "America/Asuncion", "America/Montevideo", "Africa/Johannesburg", "Africa/Maputo", "Africa/Harare",
                        "Africa/Lusaka", "Africa/Windhoek", "Africa/Luanda", "Africa/Nairobi", "Indian/Antananarivo",
                        "Indian/Mauritius", "Indian/Reunion", "Asia/Jakarta", "Asia/Makassar", "Asia/Dili"]
        return prefixes.contains { id.hasPrefix($0) }
    }
}
