-- Shared/Tests/BufferTests.lua
-- Pure buffer/stacking helper tests (run on both server and client).

Collider.describe("ClogsBridge buffer", function()
    Collider.it("stacks consecutive identical entries by Count", function()
        local buffer = {}
        ClogsBridge.BufferPush(buffer, { Text = "same", Type = "Error" }, true)
        local stacked = ClogsBridge.BufferPush(buffer, { Text = "same", Type = "Error" }, true)
        Collider.expect(stacked).to.equal(true)
        Collider.expect(#buffer).to.equal(1)
        Collider.expect(buffer[1].Count).to.equal(2)
    end)

    Collider.it("does not stack non-identical entries", function()
        local buffer = {}
        ClogsBridge.BufferPush(buffer, { Text = "a", Type = "Error" }, true)
        local stacked = ClogsBridge.BufferPush(buffer, { Text = "b", Type = "Error" }, true)
        Collider.expect(stacked).to.equal(false)
        Collider.expect(#buffer).to.equal(2)
        ClogsBridge.BufferPush(buffer, { Text = "a", Type = "Warning" }, true)
        Collider.expect(#buffer).to.equal(3)
    end)

    Collider.it("does not stack when stack_identical is false", function()
        local buffer = {}
        ClogsBridge.BufferPush(buffer, { Text = "same", Type = "Error" }, false)
        ClogsBridge.BufferPush(buffer, { Text = "same", Type = "Error" }, false)
        Collider.expect(#buffer).to.equal(2)
    end)

    Collider.it("defaults Count to 1 when absent", function()
        local buffer = {}
        ClogsBridge.BufferPush(buffer, { Text = "x", Type = "Display" }, true)
        Collider.expect(buffer[1].Count).to.equal(1)
    end)

    Collider.it("preserves the first occurrence ClientTime when stacking", function()
        local buffer = {}
        ClogsBridge.BufferPush(buffer, { Text = "same", Type = "Error", ClientTime = 111 }, true)
        ClogsBridge.BufferPush(buffer, { Text = "same", Type = "Error", ClientTime = 222 }, true)
        Collider.expect(buffer[1].ClientTime).to.equal(111)
        Collider.expect(buffer[1].Count).to.equal(2)
    end)

    Collider.it("BufferAtCapacity boundary", function()
        Collider.expect(ClogsBridge.BufferAtCapacity({}, 256)).to.equal(false)
        local buffer = { { Text = "a", Type = "D" }, { Text = "b", Type = "D" } }
        Collider.expect(ClogsBridge.BufferAtCapacity(buffer, 2)).to.equal(true)
        Collider.expect(ClogsBridge.BufferAtCapacity(buffer, 3)).to.equal(false)
    end)
end)
