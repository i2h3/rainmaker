// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The OCS response of `GET /ocs/v2.php/taskprocessing/tasktypes`, which ``Server/taskTypes()`` maps to ``TaskType`` values.
///
struct TaskTypesResponse: Decodable {
    ///
    /// The OCS envelope of the response.
    ///
    struct OCS: Decodable {
        ///
        /// The status information of the OCS envelope.
        ///
        struct Meta: Decodable {
            ///
            /// `"ok"` for a successful request.
            ///
            let status: String

            ///
            /// The OCS status code.
            ///
            let statuscode: Int

            ///
            /// A message describing the status, if any.
            ///
            let message: String?
        }

        ///
        /// The payload, which holds the task types keyed by identifier.
        ///
        struct Payload: Decodable {
            ///
            /// The task types keyed by identifier, which the entries themselves do not repeat.
            ///
            let types: [String: Entry]

            ///
            /// The keys of the payload.
            ///
            private enum CodingKeys: String, CodingKey {
                case types
            }

            ///
            /// Decode the payload, reading the empty list the server, being written in PHP, sends instead of an object when there is no task type, which is the case without an AI provider and for an account which may not use any.
            ///
            init(from decoder: any Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)

                if let list = try? container.decode([Entry].self, forKey: .types), list.isEmpty {
                    types = [:]
                } else {
                    types = try container.decode([String: Entry].self, forKey: .types)
                }
            }
        }

        ///
        /// One task type as the server lists it, without its identifier.
        ///
        struct Entry: Decodable {
            ///
            /// See ``TaskType/name``.
            ///
            let name: String

            ///
            /// See ``TaskType/description``.
            ///
            let description: String

            ///
            /// See ``TaskType/inputShape``.
            ///
            let inputShape: [String: TaskShapeSlot]?

            ///
            /// See ``TaskType/optionalInputShape``.
            ///
            let optionalInputShape: [String: TaskShapeSlot]?

            ///
            /// See ``TaskType/outputShape``.
            ///
            let outputShape: [String: TaskShapeSlot]?

            ///
            /// See ``TaskType/optionalOutputShape``.
            ///
            let optionalOutputShape: [String: TaskShapeSlot]?

            ///
            /// See ``TaskType/isInternal``.
            ///
            let isInternal: Bool?

            ///
            /// The keys of an entry.
            ///
            private enum CodingKeys: String, CodingKey {
                case name
                case description
                case inputShape
                case optionalInputShape
                case outputShape
                case optionalOutputShape
                case isInternal
            }

            ///
            /// Decode an entry, reading a shape the server sent as an empty list as empty.
            ///
            init(from decoder: any Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                name = try container.decode(String.self, forKey: .name)
                description = try container.decode(String.self, forKey: .description)
                inputShape = try Self.decodeShape(in: container, forKey: .inputShape)
                optionalInputShape = try Self.decodeShape(in: container, forKey: .optionalInputShape)
                outputShape = try Self.decodeShape(in: container, forKey: .outputShape)
                optionalOutputShape = try Self.decodeShape(in: container, forKey: .optionalOutputShape)
                isInternal = try container.decodeIfPresent(Bool.self, forKey: .isInternal)
            }

            ///
            /// Decode the shape under `key`, which the server encodes as an object when it has slots and, being written in PHP, as an empty list `[]` when it has none.
            ///
            private static func decodeShape(in container: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) throws -> [String: TaskShapeSlot]? {
                if let shape = try? container.decodeIfPresent([String: TaskShapeSlot].self, forKey: key) {
                    return shape
                }

                if let list = try? container.decodeIfPresent([TaskShapeSlot].self, forKey: key), list.isEmpty {
                    return [:]
                }

                return try container.decodeIfPresent([String: TaskShapeSlot].self, forKey: key)
            }
        }

        ///
        /// The status information.
        ///
        let meta: Meta

        ///
        /// The payload.
        ///
        let data: Payload
    }

    ///
    /// The OCS envelope.
    ///
    let ocs: OCS
}
