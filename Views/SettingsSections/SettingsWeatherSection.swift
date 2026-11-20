import SwiftUI
import Combine

/// 天气服务精化 Section（包含和风天气 Key / Host / WAQI Token、地域搜索与维护）
struct SettingsWeatherSection: View {
    @EnvironmentObject var storageManager: StorageManager
    @EnvironmentObject var weatherService: WeatherService
    @Binding var qWeatherKey: String
    @Binding var qWeatherHost: String
    @Binding var waqiToken: String
    var onSave: () -> Void
    
    @State private var isTestingWeather = false
    @State private var weatherTestMessage: String?
    @State private var locationSearchQuery: String = ""
    @State private var searchResults: [LocationInfo] = []
    @State private var isSearching = false
    @State private var cancellables = Set<AnyCancellable>()
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "cloud.sun.fill")
                    .foregroundColor(.orange)
                Text("天气服务精化")
                    .font(.headline)
                    .foregroundColor(.nearTextPrimary)
            }
            
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    SettingsInputRow(icon: "key", title: "API Key", placeholder: "填入您的 API Key", text: $qWeatherKey, isSecure: true)
                    
                    SettingsInputRow(icon: "globe", title: "API Host", placeholder: "https://devapi.qweather.com/v7", text: $qWeatherHost)
                    
                    SettingsInputRow(icon: "lock.shield", title: "WAQI Token", placeholder: "填入您的 WAQI Token", text: $waqiToken, isSecure: true)
                    
                    HStack {
                        Button(action: testWeatherConnection) {
                            HStack {
                                if isTestingWeather { ProgressView().scaleEffect(0.5) }
                                else { Image(systemName: "checkmark.shield") }
                                Text("测试 Key")
                            }
                            .font(.system(size: 12))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Color.orange.opacity(0.1))
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .disabled(isTestingWeather || qWeatherKey.isEmpty)
                        
                        if let msg = weatherTestMessage {
                            Text(msg)
                                .font(.system(size: 10))
                                .foregroundColor(msg.contains("成功") ? .green : .red)
                        }
                    }
                }
                
                Divider()
                
                VStack(alignment: .leading, spacing: 12) {
                    Text("地域维护")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.nearTextSecondary)
                    
                    // Highlighted Current Location
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当前选定地域")
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.8))
                            Text(storageManager.qWeatherLocationName)
                                .font(.system(size: 18, weight: .black))
                                .foregroundColor(.white)
                        }
                        Spacer()
                        Image(systemName: "location.fill")
                            .font(.system(size: 20))
                            .foregroundColor(.white.opacity(0.5))
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .background(LinearGradient(gradient: Gradient(colors: [.nearPrimary, .nearPrimary.opacity(0.8)]), startPoint: .topLeading, endPoint: .bottomTrailing))
                    .cornerRadius(12)
                    .shadow(color: Color.nearPrimary.opacity(0.3), radius: 8, x: 0, y: 4)

                    HStack {
                        TextField("搜索城市 (如: 济南)", text: $locationSearchQuery)
                            .textFieldStyle(PlainTextFieldStyle())
                            .padding(10)
                            .background(Color(hex: "#F1F5F9"))
                            .cornerRadius(8)
                        
                        Button(action: searchLocations) {
                            if isSearching {
                                ProgressView().scaleEffect(0.6).frame(width: 36, height: 36)
                            } else {
                                Image(systemName: "magnifyingglass")
                                    .padding(10)
                                    .background(Color.nearPrimary)
                                    .foregroundColor(.white)
                                    .cornerRadius(8)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(locationSearchQuery.isEmpty || isSearching)
                    }
                    
                    if let msg = weatherTestMessage {
                        Text(msg)
                            .font(.system(size: 11))
                            .foregroundColor(msg.contains("成功") ? .green : .red)
                            .padding(.horizontal, 4)
                    }
                    
                    if !searchResults.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("搜索建议")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.secondary)
                            
                            ScrollView {
                                VStack(spacing: 4) {
                                    ForEach(searchResults) { loc in
                                        Button(action: {
                                            storageManager.qWeatherLocationId = loc.id
                                            storageManager.qWeatherLocationName = loc.name
                                            // Save coordinates for minutely API
                                            UserDefaults.standard.set(loc.lon, forKey: "qWeatherLon")
                                            UserDefaults.standard.set(loc.lat, forKey: "qWeatherLat")
                                            
                                            storageManager.saveQWeatherKey()
                                            searchResults = []
                                            locationSearchQuery = ""
                                            weatherService.fetchWeather()
                                        }) {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 4) {
                                                    HStack(alignment: .firstTextBaseline) {
                                                        Text(loc.name).font(.system(size: 14, weight: .bold))
                                                        Text(loc.type == "city" ? "城市" : loc.type).font(.system(size: 10)).padding(.horizontal, 4).background(Color.blue.opacity(0.1)).cornerRadius(4)
                                                    }
                                                    Text("\(loc.adm2), \(loc.adm1), \(loc.country)").font(.system(size: 11)).foregroundColor(.secondary)
                                                    HStack(spacing: 12) {
                                                        Label("\(loc.lat), \(loc.lon)", systemImage: "mappin.and.ellipse")
                                                        if let tz = loc.tz {
                                                             Label(tz, systemImage: "clock")
                                                        }
                                                    }
                                                    .font(.system(size: 9))
                                                    .foregroundColor(.nearTextLight)
                                                }
                                                Spacer()
                                                if storageManager.qWeatherLocationId == loc.id {
                                                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                                                }
                                            }
                                            .padding(12)
                                            .background(storageManager.qWeatherLocationId == loc.id ? Color.nearPrimary.opacity(0.05) : Color.white)
                                            .cornerRadius(10)
                                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(storageManager.qWeatherLocationId == loc.id ? Color.nearPrimary.opacity(0.2) : Color.clear, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(2)
                            }
                            .frame(maxHeight: 280) // Control height to prevent overflow
                            .background(Color(hex: "#F8FAFC"))
                            .cornerRadius(12)
                        }
                    }
                }
            }
            .padding(16)
            .background(Color.white)
            .cornerRadius(12)
            .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
            
            Button(action: onSave) {
                Text("保存天气配置")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 40)
                    .background(Color.orange).cornerRadius(10)
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
    }
    
    private func testWeatherConnection() {
        isTestingWeather = true
        weatherTestMessage = nil
        weatherService.testConnection(key: qWeatherKey, host: qWeatherHost)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { completion in
                isTestingWeather = false
                if case .failure(let error) = completion {
                    weatherTestMessage = "测试失败: \(error.localizedDescription)"
                }
            }, receiveValue: { success in
                weatherTestMessage = success ? "Key 有效，测试成功！" : "Key 无效或异常"
            })
            .store(in: &cancellables)
    }

    private func searchLocations() {
        guard !locationSearchQuery.isEmpty else { return }
        isSearching = true
        weatherService.searchLocation(query: locationSearchQuery, key: qWeatherKey, host: qWeatherHost)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { completion in
                isSearching = false
                if case .failure(let error) = completion {
                    self.weatherTestMessage = "搜索失败: \(error.localizedDescription)"
                }
            },
                  receiveValue: { results in
                self.searchResults = results
                if results.isEmpty {
                    self.weatherTestMessage = "未找到相关城市"
                }
            })
            .store(in: &cancellables)
    }
}
