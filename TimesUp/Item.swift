//
//  Item.swift
//  TimesUp
//
//  Created by Drew Edgar on 05/11/2025.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
