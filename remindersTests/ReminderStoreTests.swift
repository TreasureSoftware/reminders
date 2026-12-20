import Testing

struct ReminderStoreTests {
	@Test func thisMacHasEveryPrivateCallTheStoreUses() {
		#expect(ReminderStore.unavailableCalls().isEmpty)
	}
}
