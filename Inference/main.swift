import Foundation

// Зависимости могут писать диагностику непосредственно в stderr, в обход
// callback. Через XPC возвращаем приложению только известные коды ошибок.
_ = freopen("/dev/null", "w", stderr)
let delegate = InferenceListener()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
