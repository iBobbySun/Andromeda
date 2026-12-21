//
//  SuperviseView.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

import SwiftUI

struct SuperviseView: View {
    @State var organisation_name = ""

    var body: some View {
        AppNavigationContainer {
            SuperviseMainView()
        }
    }

    @ViewBuilder
    private func SuperviseMainView() -> some View {
        VStack {
            TextField("Enter organisation name...", text: $organisation_name)
                .textFieldStyle(RoundedBorderTextFieldStyle())
                .padding(.trailing, 50)
                .padding(.leading, 50)
                .padding(.bottom, 10)
            Button("Supervise", action: {
                do {
                    try PlistService.shared.writeSupervisionPlist(
                        organizationName: organisation_name,
                        supervised: true
                    )
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    successVibrate()
                    if !organisation_name.isEmpty {
                        UIApplication.shared.confirmAlert(title: "Done !", body: "Your device is now supervised with the custom name \(organisation_name). Please respring now.", onOK: {respring()}, noCancel: true)
                    } else {
                        UIApplication.shared.confirmAlert(title: "Done !", body: "Your device is now supervised. Please respring now.", onOK: {respring()}, noCancel: true)
                    }
                } catch {
                    presentSupervisionError()
                }
            })
            .padding(10)
            .background(Color.accentColor)
            .cornerRadius(8)
            .foregroundColor(.black)
            Button("Unsupervise", action: {
                UIApplication.shared.confirmAlert(title: "Warning", body: "Unsupervising could break some configuration profiles. Are you sure you want to continue ?", onOK: {
                    do {
                        try PlistService.shared.writeSupervisionPlist(organizationName: nil, supervised: false)
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        UIApplication.shared.confirmAlert(title: "Done !", body: "Please respring your device.", onOK: {respring()}, noCancel: true)
                    } catch {
                        presentSupervisionError()
                    }
                }, noCancel: false)
            })
            .padding(10)
            .background(Color.accentColor)
            .cornerRadius(8)
            .foregroundColor(.black)
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Text("Supervise")
                    .font(.title2)
                    .bold()
            }
        }
    }

    private func presentSupervisionError() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        errorVibrate()
        UIApplication.shared.confirmAlert(title: "Error", body: "The app encountered an error while writing to file. Respring anyway ?", onOK: {respring()}, noCancel: false, yes: true)
    }
}

#Preview {
    SuperviseView()
}
