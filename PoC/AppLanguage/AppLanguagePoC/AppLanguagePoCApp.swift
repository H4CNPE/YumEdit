//
//  AppLanguagePoCApp.swift
//  AppLanguagePoC
//
//  One app, two read-only research screens. The App Language tab is the
//  original PoC; the Dictation tab is a separate read-only diagnostic that
//  never touches system files or preferences.
//

import SwiftUI

@main
struct AppLanguagePoCApp: App {
    var body: some Scene {
        WindowGroup {
            RootTabView()
        }
    }
}

struct RootTabView: View {
    var body: some View {
        TabView {
            ContentView()
                .tabItem {
                    Label("App 语言", systemImage: "globe")
                }

            DictationView()
                .tabItem {
                    Label("听写", systemImage: "waveform")
                }
        }
    }
}
