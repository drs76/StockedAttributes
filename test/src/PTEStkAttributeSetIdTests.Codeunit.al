namespace SinclairSoftScotland.StockedAttributes.Tests;

using SinclairSoftScotland.StockedAttributes.Inventory.StockedAttribute;
using System.TestLibraries.Utilities;

/// <summary>
/// Codeunit PTEStkAttributeSetIdTests (ID 50201).
/// The regression suite for attribute set resolution — the extension's identity mechanism.
/// These tests exist because the trie walk is the one place where a wrong answer is silent:
/// a duplicate set id does not error, it just makes a variant unfindable later.
/// </summary>
codeunit 50201 PTEStkAttributeSetIdTests
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        TestLibrary: Codeunit PTEStkAttributeTestLibrary;
        Assert: Codeunit "Library Assert";

    /// <summary>
    /// Resolving the same attribute/value combination twice must return the same set id.
    /// This is the core invariant: variant identity depends on it.
    /// </summary>
    [Test]
    procedure SameCombinationResolvesToSameSetId()
    var
        TempSetEntry: Record PTEStkAttributeSetEntry temporary;
        StkAttributeMgmt: Codeunit PTEStkAttributeMgmt;
        AttributeIDs: List of [Integer];
        ValueIDs: List of [Integer];
        FirstId: Integer;
        SecondId: Integer;
    begin
        // [GIVEN] A combination of three stocked attribute values
        BuildThreeAttributeCombination(AttributeIDs, ValueIDs);
        Assert.AreEqual(3, AttributeIDs.Count(), 'Fixture did not build three attributes.');

        // [WHEN] The same combination is resolved twice
        TestLibrary.BuildSetEntries(TempSetEntry, AttributeIDs, ValueIDs);
        FirstId := StkAttributeMgmt.GetAttributeSetID(TempSetEntry);

        TestLibrary.BuildSetEntries(TempSetEntry, AttributeIDs, ValueIDs);
        SecondId := StkAttributeMgmt.GetAttributeSetID(TempSetEntry);

        // [THEN] Both resolutions yield the same, non-zero set id
        Assert.AreNotEqual(0, FirstId, 'First resolution returned set id zero.');
        Assert.AreEqual(FirstId, SecondId, 'The same combination resolved to two different set ids.');
    end;

    /// <summary>
    /// The order the caller happens to build the entries in must not change the set id.
    /// The trie orders by AttributeValueID, which is globally unique, so the walk is a
    /// total order regardless of insertion sequence.
    /// </summary>
    [Test]
    procedure EntryOrderDoesNotChangeSetId()
    var
        TempSetEntry: Record PTEStkAttributeSetEntry temporary;
        StkAttributeMgmt: Codeunit PTEStkAttributeMgmt;
        AttributeIDs: List of [Integer];
        ValueIDs: List of [Integer];
        ReversedAttributeIDs: List of [Integer];
        ReversedValueIDs: List of [Integer];
        i: Integer;
        ForwardId: Integer;
        ReversedId: Integer;
    begin
        // [GIVEN] A three-value combination and the same combination built in reverse
        BuildThreeAttributeCombination(AttributeIDs, ValueIDs);
        for i := AttributeIDs.Count() downto 1 do begin
            ReversedAttributeIDs.Add(AttributeIDs.Get(i));
            ReversedValueIDs.Add(ValueIDs.Get(i));
        end;

        // [WHEN] Each ordering is resolved
        TestLibrary.BuildSetEntries(TempSetEntry, AttributeIDs, ValueIDs);
        ForwardId := StkAttributeMgmt.GetAttributeSetID(TempSetEntry);

        TestLibrary.BuildSetEntries(TempSetEntry, ReversedAttributeIDs, ReversedValueIDs);
        ReversedId := StkAttributeMgmt.GetAttributeSetID(TempSetEntry);

        // [THEN] They agree
        Assert.AreNotEqual(0, ForwardId, 'Forward resolution returned set id zero.');
        Assert.AreEqual(ForwardId, ReversedId, 'Entry order changed the resolved set id.');
    end;

    /// <summary>
    /// Two genuinely different combinations must not collide onto one set id.
    /// </summary>
    [Test]
    procedure DifferentCombinationsResolveToDifferentSetIds()
    var
        TempSetEntry: Record PTEStkAttributeSetEntry temporary;
        StkAttributeMgmt: Codeunit PTEStkAttributeMgmt;
        AttributeIDs: List of [Integer];
        ValueIDs: List of [Integer];
        AltValueIDs: List of [Integer];
        AttrId: Integer;
        FirstId: Integer;
        OtherId: Integer;
        i: Integer;
    begin
        // [GIVEN] One combination, and a second differing in a single value
        BuildThreeAttributeCombination(AttributeIDs, ValueIDs);
        AttrId := AttributeIDs.Get(1);
        for i := 1 to ValueIDs.Count() do
            AltValueIDs.Add(ValueIDs.Get(i));
        AltValueIDs.Set(1, TestLibrary.CreateAttributeValue(AttrId, 'ALT' + TestLibrary.UniqueSuffix()));

        // [WHEN] Both are resolved
        TestLibrary.BuildSetEntries(TempSetEntry, AttributeIDs, ValueIDs);
        FirstId := StkAttributeMgmt.GetAttributeSetID(TempSetEntry);

        TestLibrary.BuildSetEntries(TempSetEntry, AttributeIDs, AltValueIDs);
        OtherId := StkAttributeMgmt.GetAttributeSetID(TempSetEntry);

        // [THEN] They are distinct
        Assert.AreNotEqual(FirstId, OtherId, 'Two different combinations collided onto one set id.');
    end;

    /// <summary>
    /// The cached walk must agree with the uncached one. This guards the performance cache
    /// against silently returning a different identity from the plain path.
    /// </summary>
    [Test]
    procedure CachedWalkAgreesWithUncachedWalk()
    var
        TempSetEntry: Record PTEStkAttributeSetEntry temporary;
        SetEntry: Record PTEStkAttributeSetEntry;
        StkAttributeMgmt: Codeunit PTEStkAttributeMgmt;
        NodeCache: Dictionary of [Text, Integer];
        AttributeIDs: List of [Integer];
        ValueIDs: List of [Integer];
        PlainId: Integer;
        CachedId: Integer;
        SecondCachedId: Integer;
    begin
        // [GIVEN] A combination resolved through the plain wrapper
        BuildThreeAttributeCombination(AttributeIDs, ValueIDs);
        TestLibrary.BuildSetEntries(TempSetEntry, AttributeIDs, ValueIDs);
        PlainId := StkAttributeMgmt.GetAttributeSetID(TempSetEntry);

        // [WHEN] The same combination is resolved through the caching walk, twice,
        // so the second pass is served entirely from the cache
        TestLibrary.BuildSetEntries(TempSetEntry, AttributeIDs, ValueIDs);
        CachedId := SetEntry.GetAttributeSetIDCached(TempSetEntry, NodeCache);

        TestLibrary.BuildSetEntries(TempSetEntry, AttributeIDs, ValueIDs);
        SecondCachedId := SetEntry.GetAttributeSetIDCached(TempSetEntry, NodeCache);

        // [THEN] All three agree
        Assert.AreNotEqual(0, PlainId, 'Plain resolution returned set id zero.');
        Assert.AreEqual(PlainId, CachedId, 'The cached walk disagreed with the plain walk.');
        Assert.AreEqual(PlainId, SecondCachedId, 'The cache-served walk returned a different set id.');
    end;

    local procedure BuildThreeAttributeCombination(var AttributeIDs: List of [Integer]; var ValueIDs: List of [Integer])
    var
        Suffix: Text;
        AttrId: Integer;
        i: Integer;
    begin
        Clear(AttributeIDs);
        Clear(ValueIDs);
        Suffix := TestLibrary.UniqueSuffix();
        for i := 1 to 3 do begin
            AttrId := TestLibrary.CreateStockedAttribute(CopyStr('ATTR' + Format(i) + Suffix, 1, 250));
            AttributeIDs.Add(AttrId);
            ValueIDs.Add(TestLibrary.CreateAttributeValue(AttrId, CopyStr('VAL' + Format(i) + Suffix, 1, 250)));
        end;
    end;
}
