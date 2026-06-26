//
//  ConcurrencyProj_1App.swift
//  ConcurrencyProj-1
//
//  Created by Praveen V on 27/06/26.
//

import SwiftUI
import CoreData

@main
struct ConcurrencyProj_1App: App {
    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
        }
    }
}
