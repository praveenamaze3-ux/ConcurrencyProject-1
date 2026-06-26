//
//  ContentView.swift
//  ConcurrencyProj-1
//
//  Created by Praveen V on 27/06/26.
//

import SwiftUI
internal import Combine

// MARK: - Domain model

struct ImageItem: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let url: URL
}

// MARK: - Actor-based response cache

actor ImageCache {
    static let shared = ImageCache()

    private var storage: [URL: Data] = [:]
    func cached(for url: URL) -> Data? {
        storage[url]
    }

    /// Stores fetched data in the cache.
    func store(_ data: Data, for url: URL) {
        storage[url] = data
    }

    /// Removes everything from the cache.
    func clear() {
        storage.removeAll()
    }

    var count: Int {
        storage.count
    }
}

// MARK: - Errors

enum DownloadError: LocalizedError {
    case invalidImageData

    var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "The downloaded data could not be decoded into an image."
        }
    }
}

// MARK: - Downloader

/// Coordinates fetching, caching, and decoding of images.
struct ImageDownloader {
    let cache: ImageCache

    /// Fetches a single image, checking the cache first.
    func fetchImage(from url: URL) async throws -> UIImage {
        // 1. Check cache first.
        if let cachedData = await cache.cached(for: url) {
            guard let image = UIImage(data: cachedData) else {
                throw DownloadError.invalidImageData
            }
            return image
        }

        // 2. Not cached — download over the network.
        let (data, _) = try await URLSession.shared.data(from: url)

        guard let image = UIImage(data: data) else {
            throw DownloadError.invalidImageData
        }

        // 3. Populate the cache for next time.
        await cache.store(data, for: url)

        return image
    }
    func fetchImages(from items: [ImageItem]) async -> [UUID: Result<UIImage, Error>] {
        await withTaskGroup(of: (UUID, Result<UIImage, Error>).self) { group in
            for item in items {
                group.addTask {
                    do {
                        let image = try await fetchImage(from: item.url)
                        return (item.id, .success(image))
                    } catch {
                        return (item.id, .failure(error))
                    }
                }
            }

            var results: [UUID: Result<UIImage, Error>] = [:]
            for await (id, result) in group {
                results[id] = result
            }
            return results
        }
    }

    func fetchThree(_ first: URL, _ second: URL, _ third: URL) async throws -> (UIImage, UIImage, UIImage) {
        async let a = fetchImage(from: first)
        async let b = fetchImage(from: second)
        async let c = fetchImage(from: third)

        // Downloads for a, b, and c are already in flight by this point.
        return try await (a, b, c)
    }
}

// MARK: - View model

@MainActor
final class GalleryViewModel: ObservableObject {
    @Published var images: [UUID: UIImage] = [:]
    @Published var errors: [UUID: String] = [:]
    @Published var isLoading = false
    @Published var cacheCount = 0

    private let downloader = ImageDownloader(cache: .shared)

    let items: [ImageItem] = [
        ImageItem(name: "Picsum 1", url: URL(string: "https://picsum.photos/id/10/600/400")!),
        ImageItem(name: "Picsum 2", url: URL(string: "https://picsum.photos/id/20/600/400")!),
        ImageItem(name: "Picsum 3", url: URL(string: "https://picsum.photos/id/30/600/400")!),
        ImageItem(name: "Picsum 4", url: URL(string: "https://picsum.photos/id/40/600/400")!),
        ImageItem(name: "Picsum 5", url: URL(string: "https://picsum.photos/id/50/600/400")!),
    ]

    func loadAll() async {
        isLoading = true
        defer { isLoading = false }

        let results = await downloader.fetchImages(from: items)

        for (id, result) in results {
            switch result {
            case .success(let image):
                images[id] = image
            case .failure(let error):
                errors[id] = error.localizedDescription
            }
        }

        cacheCount = await downloader.cache.count
    }

    func clearCache() async {
        await downloader.cache.clear()
        cacheCount = await downloader.cache.count
        images.removeAll()
        errors.removeAll()
    }
}

// MARK: - SwiftUI views

struct GalleryView: View {
    @StateObject private var viewModel = GalleryViewModel()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(viewModel.items) { item in
                        ImageRow(
                            item: item,
                            image: viewModel.images[item.id],
                            errorMessage: viewModel.errors[item.id],
                            isLoading: viewModel.isLoading
                        )
                    }
                } header: {
                    Text("Cached items: \(viewModel.cacheCount)")
                }
            }
            .navigationTitle("Async Gallery")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if viewModel.isLoading {
                        ProgressView()
                    } else {
                        Button("Reload") {
                            Task { await viewModel.loadAll() }
                        }
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear Cache", role: .destructive) {
                        Task { await viewModel.clearCache() }
                    }
                }
            }
            .task {
                await viewModel.loadAll()
            }
        }
    }
}

struct ImageRow: View {
    let item: ImageItem
    let image: UIImage?
    let errorMessage: String?
    let isLoading: Bool

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else if errorMessage != nil {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                } else {
                    ProgressView()
                }
            }
            .frame(width: 60, height: 60)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .background(Color.gray.opacity(0.15))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.headline)
                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if image != nil {
                    Text("Loaded")
                        .font(.caption)
                        .foregroundStyle(.green)
                } else {
                    Text("Loading…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    GalleryView()
}
