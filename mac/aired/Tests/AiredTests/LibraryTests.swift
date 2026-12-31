import Testing
@testable import Aired

@Test func matchesDifferentSpellingsOfAShow() {
    let names = ["Captain’s Log & Co", "captains.log.and.co", "Captain's Log & Co. (2024) [tmdbid-7]", "Captains Log and Co 2024"]
    #expect(Set(names.map(Release.key)).count == 1)
    #expect(Release.key("1923") == "1923")
    #expect(Release.key("Low Tide AU") != Release.key("Low Tide"))
}
