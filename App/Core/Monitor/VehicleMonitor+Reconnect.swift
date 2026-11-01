extension VehicleMonitor {
    /// Nút Thử lại và Nối thiết bị: bản Mô phỏng về kịch bản thường, mạch thật thử nối lại.
    func reconnect() {
        if isSimulated { runScenario(.normal) } else { retryConnection() }
    }
}
