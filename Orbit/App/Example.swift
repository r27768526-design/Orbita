import Foundation

enum Example {
    static let plan = [
        ["Алгебра","Биология","История","Английский язык","Информатика"],
        ["Русский язык","Физика","Алгебра","География","История"],
        ["Геометрия","Литература","Биология","Физика","Информатика"],
        ["Алгебра","Русский язык","География","История","Английский язык"],
        ["Физика","Геометрия","Информатика","Литература","Биология"], [], []
    ]
    static let rooms = ["305","214","110","209","312"]
    static let subjects = ["Алгебра","Геометрия","Физика","История","Биология","Информатика"]
    static let pairs = [[5,5,5,5,4],[5,4,4,5,5],[4,5,4,4,5],[5,5,5,4,5],[4,4,5,3,5],[5,5,5,5,5]]
    static let finalMarks = [5,4,4,5,4,5]
    static func data(period: Int) -> [Subject] {
        let month = ["октября","декабря","марта","мая"][period-1]
        let days = [11,9,7,5,3]
        let names = ["Устный ответ","Самостоятельная","Домашнее задание","Тест","Контрольная"]
        let weights = [20,15,10,15,30]
        return subjects.indices.map { i in
            let grades: [Grade] = (0..<5).map { j in
                Grade(value:pairs[(i+period+4)%6][j],weight:weights[j],date:"\(days[j]) \(month)",work:names[j])
            }
            return Subject(title:subjects[i],period:period,grades:grades,updated:.distantPast)
        }
    }
    struct Assignment: Identifiable {
        var id: Int
        var title: String
        var body: String
        var days: Int
    }
    static let tasks = [Assignment(id:1,title:"Алгебра",body:"Решить уравнения № 218 и 219",days:1),
                        Assignment(id:2,title:"История",body:"Составить план по § 16",days:1),
                        Assignment(id:3,title:"Физика",body:"Повторить законы Ньютона",days:2),
                        Assignment(id:4,title:"Биология",body:"Заполнить таблицу по § 8",days:3)]
}
