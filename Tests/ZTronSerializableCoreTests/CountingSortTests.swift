import Testing
@testable import ZTronSerializableCore

@Test func testCountingSort() async throws {
    
    let array = [2,3,2,5,7,3,1,3,5]
    let sortedArray = array.countingSort()
    
    for i in 1..<sortedArray.count {
        #expect(sortedArray[i-1] <= sortedArray[i])
    }
    
    let allNegativeArray = [-2,-3,-2,-5,-7,-3,-1,-3,-5]
    let allNegativeSortedArray = allNegativeArray.countingSort()
    
    for i in 1..<allNegativeSortedArray.count {
        #expect(allNegativeSortedArray[i-1] <= allNegativeSortedArray[i])
    }

    let mixedArray = [-2,-3,-2,-5,7,3,1,3,5]
    let sortedMixedArray = mixedArray.countingSort()
    
    for i in 1..<sortedMixedArray.count {
        #expect(sortedMixedArray[i-1] <= sortedMixedArray[i])
    }
    
}

@Test func validatePositionsAcceptsOnlyPermutationsOfTheFirstIntegers() {
    #expect(Validator.validatePositions([]))
    #expect(Validator.validatePositions([0]))
    #expect(Validator.validatePositions([2, 0, 1]))

    #expect(!Validator.validatePositions([0, 0, 1]))
    #expect(!Validator.validatePositions([1, 2]))
    #expect(!Validator.validatePositions([-1, 0]))
}
