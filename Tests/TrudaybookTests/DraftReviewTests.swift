import Testing
@testable import TrudaybookCore

@Suite("Короткий ответ на сообщение о ходе работ")
struct DraftReviewTests {
    @Test("В сообщении нет вопроса, но черновик обещает ещё не согласованный срок")
    func commitment() throws {
        let status = "Точные сроки исправления пока назвать не можем."
        let source = "Здравствуйте!\n\(status) Ориентир — конец спринта."
        for draft in ["спасибо мы исправим опечатку за спринт", "спасибо мы сделаем иллюстрацию за спринт"] {
            let result = try #require(DraftReview.unconfirmedDeadline(source: source, draft: draft))
            #expect(result.source == status)
            #expect(result.promise == draft)
        }
    }

    @Test("Ищем основание за ссылкой и длинным пояснением, цитаты дословные")
    func longStatus() throws {
        let intro = String(repeating: "описание чернового макета, ", count: 13)
        let source = "Детали на https://example.org/mock?id=4 (\(intro)эскизы готовы), сроки  пока дать не могут, ждём решения редакции."
        let draft = "Спасибо!\nМы сделаем макет за два дня."
        let result = try #require(DraftReview.unconfirmedDeadline(source: source, draft: draft))
        #expect(source.contains(result.source))
        #expect(result.source.contains("сроки  пока дать не могут"))
        #expect(result.source.count <= 180)
        #expect(result.promise == "Мы сделаем макет за два дня.")
    }

    @Test("Предварительная оценка, вопрос и отрицание не равны обещанию")
    func notAPromise() {
        let status = "Сроки ещё не согласованы."
        for draft in [
            "Спасибо, принято.", "Завтра уточню срок.", "Мы подготовим иллюстрацию.", "Сделаем макет к пятнице?",
            "Завтра пришлю обновлённый статус.", "Мы подготовим подписи к 3 эскизам.", "Рассчитываем, что закончим завтра.",
            "Думаю, сделаем за спринт.", "Ориентировочно закончим к пятнице.", "Завершим за неделю, если получим ответ.",
            "Попробуем. Сделаем за неделю.", "Не обещаю, что сделаем к пятнице.", "Подготовим за неделю. Это только ориентир.",
            "Мы не сделаем иллюстрацию за неделю.", "Вопрос в том, закончим ли мы работу завтра.",
            "Спасибо!\n> Завтра закончим."
        ] {
            #expect(DraftReview.unconfirmedDeadline(source: status, draft: draft) == nil)
        }
    }

    @Test("Для замечания нужен именно несогласованный срок")
    func notADeadline() {
        let draft = "К пятнице завершим макет."
        for status in [
            "Тираж пока не согласован.", "Пока нет названия для проекта.", "Ориентир — здание библиотеки.",
            "Сроки пока не определены?", "Сроки согласованы.", "Дата пока не определена. Теперь дата подтверждена.",
            "> Сроки не согласованы."
        ] {
            #expect(DraftReview.unconfirmedDeadline(source: status, draft: draft) == nil)
        }
        #expect(DraftReview.unconfirmedDeadline(source: "Ориентир — конец следующего спринта.", draft: draft) != nil)
    }

    @Test("Переписка на английском и китайском")
    func languages() {
        let english = "The delivery date hasn't been confirmed."
        #expect(DraftReview.unconfirmedDeadline(source: english, draft: "We'll finish the sketch by Friday.") != nil)
        #expect(DraftReview.unconfirmedDeadline(source: english, draft: "We hope we'll finish it by Friday.") == nil)
        let chinese = "交付时间尚未确定。"
        #expect(DraftReview.unconfirmedDeadline(source: chinese, draft: "我们会在下周完成。") != nil)
        #expect(DraftReview.unconfirmedDeadline(source: chinese, draft: "我们会尽量在下周完成。") == nil)
    }

    @Test("Без подстановки новых слов, фамилий и сроков")
    func punctuation() {
        #expect(DraftReview.polished("спасибо мы сделаем иллюстрацию за спринт") == "Спасибо! Мы сделаем иллюстрацию за спринт.")
        #expect(DraftReview.polished("спасибо мы исправим опечатку за спринт") == "Спасибо! Мы исправим опечатку за спринт.")
        #expect(DraftReview.polished("мы подготовим 2 эскиза к пятнице") == "Мы подготовим 2 эскиза к пятнице.")
        #expect(DraftReview.polished("thanks we'll send 3 drafts") == "Thanks! We'll send 3 drafts.")
        #expect(DraftReview.polished("谢谢我们会在下周完成") == "谢谢！我们会在下周完成。")
    }

    @Test("Не меняем уже оформленное, неоднозначное и нетекстовое")
    func preserve() {
        for draft in [
            "Спасибо! Мы проверим макет.", "спасибо за рисунки", "мы закончим к пятнице?", "проверим ли мы макет",
            "если успеем сделаем завтра", "мы сделаем это :)", "мы исправим завтра 🙂", "let x = 1",
            "мы проверим https://example.org", "отправлю [уточнить]", "мы проверим\nи сообщим", "我们会完成吗"
        ] {
            #expect(DraftReview.polished(draft) == nil)
        }
    }
}
