-- Client-side collider fixture test.
-- Proves collider can enumerate, load and run an EXTERNAL package's client test
-- files (driven by collider's Client/Tests/ClientEnumerationTests.lua). Only
-- meaningful when collider is loaded; the test is a no-op signal otherwise.
Collider.describe("External client test fixture", function()
    Collider.it("signals collider that this external test executed", function()
        Collider.MarkExternalTestRan()
    end)
end)
