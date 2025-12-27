import SwiftUI

struct NetworkImage<Placeholder: View>: View {
    let url: URL
    let placeholder: () -> Placeholder
    
    @State private var image: Image?
    @State private var isLoading = false
    @State private var hasError = false
    
    init(url: URL, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.placeholder = placeholder
    }
    
    var body: some View {
        Group {
            if let image = image {
                image
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                placeholder()
                    .opacity(isLoading ? 0.5 : 1.0)
                    .onAppear {
                        loadImage()
                    }
            }
        }
    }
    
    private func loadImage() {
        guard !isLoading && image == nil && !hasError else { return }
        isLoading = true
        print("[NetworkImage] Loading: \(url.absoluteString)")
        
        var request = URLRequest(url: url)
        // Wikimedia often requires a User-Agent
        request.setValue("BootCraft/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .returnCacheDataElseLoad
        
        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                isLoading = false
                
                if let error = error {
                    print("[NetworkImage] Error loading \(url): \(error.localizedDescription)")
                    hasError = true
                    return
                }
                
                guard let data = data, let nsImage = NSImage(data: data) else {
                    print("[NetworkImage] Invalid data for \(url)")
                    hasError = true
                    return
                }
                
                print("[NetworkImage] Success: \(url.lastPathComponent)")
                self.image = Image(nsImage: nsImage)
            }
        }.resume()
    }
}
