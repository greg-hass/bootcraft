import XCTest
@testable import BootCraft

final class GRUBServiceTests: XCTestCase {
    
    var grubService: GRUBService!
    let config = BootCraftConfiguration()
    
    override func setUp() {
        super.setUp()
        grubService = GRUBService()
    }
    
    func testEmptyConfigGeneration() {
        let isos: [ISOFile] = []
        let grubCfg = grubService.generateGRUBConfig(for: isos, config: config)
        
        XCTAssertTrue(grubCfg.contains("set default=0"), "Config should set default")
        XCTAssertTrue(grubCfg.contains("set timeout=5"), "Config should set timeout")
        XCTAssertFalse(grubCfg.contains("menuentry"), "Config for empty ISOs should not contain menu entries")
    }
    
    func testMenuEntryGeneration() {
        // Create a mock ISOFile
        let isoURL = URL(fileURLWithPath: "/path/to/ubuntu-25.10.iso")
        guard let iso = try? ISOFile(url: isoURL) else {
            XCTFail("Failed to create mock ISOFile")
            return
        }
        
        let grubCfg = grubService.generateGRUBConfig(for: [iso], config: config)
        
        // Verify common GRUB commands
        XCTAssertTrue(grubCfg.contains("menuentry 'Ubuntu'"), "Config should contain Ubuntu menu entry")
        XCTAssertTrue(grubCfg.contains("linux"), "Config should contain linux command")
        XCTAssertTrue(grubCfg.contains("initrd"), "Config should contain initrd command")
        
        // Verify path sanitization (dots converted to underscores)
        XCTAssertTrue(grubCfg.contains("ubuntu-25_10"), "Config should use sanitized ISO name in paths")
    }
    
    func testPersistenceParamGeneration() {
        // Create a mock ISOFile
        let isoURL = URL(fileURLWithPath: "/path/to/ubuntu.iso")
        guard let iso = try? ISOFile(url: isoURL) else {
            XCTFail("Failed to create mock ISOFile")
            return
        }
        
        // In reality, search logic would detect if persistence exists on disk
        // but the config generator should include it if we pass a specific flag/state
        // For now, let's verify if the base distro params are included
        let grubCfg = grubService.generateGRUBConfig(for: [iso], config: config)
        
        let metadata = iso.distroType.metadata
        for param in metadata.bootParams {
            XCTAssertTrue(grubCfg.contains(param), "Config should include boot param: \(param)")
        }
    }
}
