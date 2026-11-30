import Foundation

/// Why a configuration file could not be used. `description` names the file and what is wrong.
///
/// It is named for the layout files it was first written for. Every configuration file is
/// read through it.
public struct ConfigurationFileError: Error, Sendable, Hashable, CustomStringConvertible {
    public var fileName: String
    /// Where in the file, such as `savedFilters[0].filter.sets[1]`. Empty for the whole file.
    public var path: String
    public var problem: String

    public init(fileName: String, path: String = "", problem: String) {
        self.fileName = fileName
        self.path = path
        self.problem = problem
    }

    public var description: String {
        path.isEmpty ? "\(fileName): \(problem)" : "\(fileName), at \(path): \(problem)"
    }
}

extension ConfigurationFileError {
    /// Says where in a file a decoding error is, and what is wrong, in plain words.
    static func describe(_ error: DecodingError, fileName: String) -> ConfigurationFileError {
        func path(_ codingPath: [any CodingKey]) -> String {
            var text = ""
            for key in codingPath {
                if let index = key.intValue {
                    text += "[\(index)]"
                } else {
                    text += text.isEmpty ? key.stringValue : ".\(key.stringValue)"
                }
            }
            return text
        }
        switch error {
        case .dataCorrupted(let context):
            if context.codingPath.isEmpty {
                let reason = (context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
                return ConfigurationFileError(fileName: fileName, problem: "this is not valid JSON" + (reason.map { " (\($0))" } ?? ""))
            }
            return ConfigurationFileError(fileName: fileName, path: path(context.codingPath), problem: context.debugDescription)
        case .keyNotFound(let key, let context):
            return ConfigurationFileError(fileName: fileName, path: path(context.codingPath + [key]), problem: "\"\(key.stringValue)\" is missing")
        case .typeMismatch(let type, let context):
            return ConfigurationFileError(fileName: fileName, path: path(context.codingPath), problem: "expected \(readable(type))")
        case .valueNotFound(let type, let context):
            return ConfigurationFileError(fileName: fileName, path: path(context.codingPath), problem: "expected \(readable(type)), found null")
        @unknown default:
            return ConfigurationFileError(fileName: fileName, problem: String(describing: error))
        }
    }

    static func readable(_ type: Any.Type) -> String {
        switch type {
        case is String.Type: "text"
        case is Int.Type: "a whole number"
        case is Double.Type: "a number"
        case is Bool.Type: "true or false"
        default:
            String(describing: type).hasPrefix("Array") ? "a list" : "an object"
        }
    }
}
