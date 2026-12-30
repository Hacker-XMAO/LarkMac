import Foundation

extension Calendar {
    static var local: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        return calendar
    }

    func monthStart(_ date: Date) -> Date {
        dateInterval(of: .month, for: date)!.start
    }

    func grid(for date: Date) -> [Date] {
        let first = monthStart(date)
        let offset = (component(.weekday, from: first) - firstWeekday + 7) % 7
        let count = range(of: .day, in: .month, for: first)!.count
        let weeks = (offset + count + 6) / 7
        return (0..<(weeks * 7)).map { self.date(byAdding: .day, value: $0 - offset, to: first)! }
    }

    func dayLabel(_ date: Date) -> String {
        let week = ["日", "一", "二", "三", "四", "五", "六"][component(.weekday, from: date) - 1]
        return "\(component(.month, from: date))月\(component(.day, from: date))日  周\(week)"
    }

    func timeLabel(_ date: Date) -> String {
        String(format: "%02d:%02d", component(.hour, from: date), component(.minute, from: date))
    }
}

struct Event: Identifiable, Equatable {
    let id: String
    let title: String
    let location: String?
    let start: Date
    let end: Date
    let allDay: Bool

    func overlaps(_ day: DateInterval) -> Bool {
        start < day.end && (end > day.start || (end == start && start >= day.start))
    }

    func timeRange(on day: Date, calendar: Calendar) -> (String, String?) {
        if allDay { return ("全天", nil) }
        let span = calendar.dateInterval(of: .day, for: day)!
        let from = start < span.start ? "前日" : calendar.timeLabel(start)
        let to = end > span.end ? "次日" : end == span.end ? "24:00" : calendar.timeLabel(end)
        return (from, start == end ? nil : to)
    }

    static func decode(_ data: Data, calendar: Calendar) throws -> [Event] {
        struct Point: Decodable {
            let datetime: String?
            let date: String?
            let timestamp: String?
        }
        struct Place: Decodable {
            let name: String?
            let address: String?
        }
        struct Item: Decodable {
            let eventId: String?
            let summary: String?
            let location: Place?
            let status: String?
            let startTime: Point?
            let endTime: Point?
        }
        struct Response: Decodable {
            let ok: Bool
            let data: [Item]?
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let response = try? decoder.decode(Response.self, from: data),
              response.ok, let items = response.data else { throw LarkError.badResponse }

        let iso = ISO8601DateFormatter()
        let precise = ISO8601DateFormatter()
        precise.formatOptions.insert(.withFractionalSeconds)
        let dates = DateFormatter()
        dates.locale = Locale(identifier: "en_US_POSIX")
        dates.calendar = calendar
        dates.timeZone = calendar.timeZone
        dates.dateFormat = "yyyy-MM-dd"

        func instant(_ point: Point) -> Date? {
            if let date = point.datetime, !date.isEmpty {
                return iso.date(from: date) ?? precise.date(from: date)
            }
            if let value = point.timestamp, let seconds = TimeInterval(value), seconds > 0 {
                return Date(timeIntervalSince1970: seconds)
            }
            return point.date.flatMap(dates.date(from:))
        }

        var seen = Set<String>()
        var result = [Event]()
        for item in items where item.status != "cancelled" {
            guard let first = item.startTime, let last = item.endTime,
                  let start = instant(first), let finish = instant(last) else {
                throw LarkError.badResponse
            }
            // +agenda returns the last included date for all-day events.
            let allDay = !(first.date ?? "").isEmpty && (first.datetime ?? "").isEmpty
            let end = allDay ? calendar.date(byAdding: .day, value: 1, to: finish)! : finish
            guard end >= start else { throw LarkError.badResponse }
            let name = item.summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let place = [item.location?.name, item.location?.address]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            let id = "\(item.eventId ?? name)|\(start.timeIntervalSince1970)|\(end.timeIntervalSince1970)"
            guard seen.insert(id).inserted else { continue }
            result.append(Event(id: id, title: name.isEmpty ? "无标题日程" : name,
                                location: place, start: start, end: end, allDay: allDay))
        }
        return result.sorted {
            if $0.allDay != $1.allDay { return $0.allDay }
            if $0.start != $1.start { return $0.start < $1.start }
            return $0.title < $1.title
        }
    }
}
