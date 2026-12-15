@testset "record_test_property!" begin
    ts = @testset ReportingTestSet begin end
    @test TestReports.record_test_property!(ts, "id", 1) === ts
    @test TestReports.test_properties(ts) == ["id" => 1]
end

@testset "flatten_results!" begin
    # Simple top level results
    ts = @testset TestReportingTestSet "Top-Level" begin
        @test 1 == 1
        @test 2 == 2
    end
    flattened_testsets = TestReports.flatten_results!(ts)
    @test flattened_testsets isa Vector
    @test length(flattened_testsets) == 1
    @test all(ts -> ts isa AbstractTestSet, flattened_testsets)
    @test flattened_testsets[1].description == "Top-Level"
    @test length(flattened_testsets[1].results) == 2
    @test all(r -> r isa Result, flattened_testsets[1].results)

    # Mix of top level testset and results
    ts = @testset TestReportingTestSet "Top-Level" begin
        @test 1 == 1
        @test 2 == 2
        @testset "Inner" begin
            @test 3 == 3
            @test 4 == 4
        end
    end
    flattened_testsets = TestReports.flatten_results!(ts)
    @test length(flattened_testsets) == 2
    @test all(ts -> ts isa AbstractTestSet, flattened_testsets)
    @test flattened_testsets[1].description == "Top-Level"
    @test length(flattened_testsets[1].results) == 2
    @test all(r -> r isa Result, flattened_testsets[1].results)
    @test flattened_testsets[2].description == "Top-Level/Inner"
    @test length(flattened_testsets[2].results) == 2
    @test all(r -> r isa Result, flattened_testsets[2].results)

    # Top-level named
    ts = @testset TestReportingTestSet "Top-Level" begin
        @testset "Inner" begin
            @test 1 == 1
            @test 2 == 2
        end
    end
    flattened_testsets = TestReports.flatten_results!(ts)
    @test length(flattened_testsets) == 1
    @test flattened_testsets[1].description == "Top-Level/Inner"

    # Top-level unnamed
    ts = @testset TestReportingTestSet "" begin
        @testset "Inner" begin
            @test 1 == 1
            @test 2 == 2
        end
    end
    flattened_testsets = TestReports.flatten_results!(ts)
    @test length(flattened_testsets) == 1
    @test flattened_testsets[1].description == "Inner"

    ts = @testset TestReportingTestSet begin
        @testset "Inner" begin
            @test 1 == 1
            @test 2 == 2
        end
    end
    flattened_testsets = TestReports.flatten_results!(ts)
    @test length(flattened_testsets) == 1
    @test flattened_testsets[1].description == "Inner"

    # Single nested test
    ts = @testset TestReportingTestSet "Nested" begin
        @testset "1" begin
            @testset "2" begin
                @testset "3" begin
                    @test 1 == 1
                end
            end
        end
    end
    flattened_testsets = TestReports.flatten_results!(ts)
    @test length(flattened_testsets) == 1
    @test flattened_testsets[1] isa AbstractTestSet
    @test flattened_testsets[1].description == "Nested/1/2/3"

    # Different level nested tests
    ts = @testset TestReportingTestSet "Nested" begin
        @testset "1" begin
            @testset "2" begin
                @testset "3" begin
                    @test 1 == 1
                end
                @test 2 == 2
            end
        end
    end
    flattened_testsets = TestReports.flatten_results!(ts)
    @test length(flattened_testsets) == 2
    @test all(ts -> ts isa AbstractTestSet, flattened_testsets)
    @test flattened_testsets[1].description == "Nested/1/2"
    @test flattened_testsets[2].description == "Nested/1/2/3"
end

@testset "ReportingTestSet Display" begin
    # Test adding of results
    ts_default = Test.DefaultTestSet("")
    TestReports.add_to_ts_default!(ts_default, Test.Pass(:null, nothing, nothing, nothing))
    @test length(ts_default.results) == 0
    @test ts_default.n_passed == 1
    TestReports.add_to_ts_default!(ts_default, Test.Fail(:null,:(1==2),nothing,nothing,LineNumberNode(1)))
    @test ts_default.n_passed == 1
    @test typeof(ts_default.results[1]) == Test.Fail
    TestReports.add_to_ts_default!(ts_default, Test.Error(:null,:(1==2),nothing,nothing,LineNumberNode(1)))
    @test ts_default.n_passed == 1
    @test typeof(ts_default.results[2]) == Test.Error

    # Test adding of test set
    ts_reporting = ReportingTestSet("rts")
    Test.record(ts_reporting, Test.Pass(:null, nothing, nothing, nothing))
    TestReports.add_to_ts_default!(ts_default, ts_reporting)
    @test typeof(ts_default.results[3]) == Test.DefaultTestSet

    # Test displaying of results doesn't change reporting test set
    ts_reporting_copy = deepcopy(ts_reporting)
    @test TestReports.display_reporting_testset(ts_reporting) == nothing
    @test ts_reporting_copy.results == ts_reporting.results

    # Test fail/error in results doesn't throw error
    Test.record(ts_reporting, Fail(Symbol(), 1, "1", "1", LineNumberNode(1)))
    @test TestReports.display_reporting_testset(ts_reporting) == nothing

    # Test for custom testsets (Issue #36)
    TestReports.add_to_ts_default!(ts_default, TestReportingTestSet(""))
    @test ts_default.results[end] isa TestReportingTestSet

    # Displayed duration of a sub-testset reflects its `time_taken`, not display overhead
    if VERSION >= v"1.8"
        ts_outer = ReportingTestSet("outer")
        ts_inner = ReportingTestSet("inner")
        Test.record(ts_inner, Test.Pass(:null, nothing, nothing, nothing))
        ts_inner.time_taken = Millisecond(4300)
        Test.record(ts_outer, ts_inner)
        # The finished sub-testset is recorded into the enclosing testset, so capture it there
        ts_capture = @testset DefaultTestSet "capture" begin
            TestReports.display_reporting_testset(ts_outer)
        end
        ts_displayed = ts_capture.results[end]
        @test ts_displayed.description == "inner"
        @test 4.29 <= ts_displayed.time_end - ts_displayed.time_start < 6.0
    end

    ## Julia 1.13+ errors when a finished DefaultTestSet is finished again.
    ## TestItemRunner records such sets. Older versions do not error.
    @static if VERSION >= v"1.13"
        @testset "already finished DefaultTestSet" begin
            ts_inner = DefaultTestSet("inner")
            Test.record(ts_inner, Test.Fail(:test, :(1 == 2), nothing, nothing, LineNumberNode(1)))
            ts_outer = ReportingTestSet("outer")
            Test.@with_testset ts_outer begin
                Test.finish(ts_inner)
            end
            @test TestReports.display_reporting_testset(ts_outer) === nothing
        end
    end
end

@testset "any_problems" begin
    pass = Pass(Symbol(), nothing, nothing, nothing)
    fail = Fail(Symbol(), "false", nothing, nothing, LineNumberNode(1))

    @testset "results" begin
        @test any_problems(pass) === false
        @test any_problems(fail) === true
        @test any_problems(Broken(Symbol(1), nothing)) === false
        @test any_problems(Error(Symbol(), nothing, nothing, nothing, LineNumberNode(1))) === true
    end

    @testset "testsets" begin
        ts = DefaultTestSet("")
        Test.record(ts, pass)
        @test any_problems(ts) === false
        Test.record(ts, fail)
        @test any_problems(ts) === true

        ts = ReportingTestSet("")
        Test.record(ts, pass)
        @test any_problems(ts) === false
        Test.record(ts, fail)
        @test any_problems(ts) === true
    end

    @testset "vector" begin
        ts = [ReportingTestSet("first"), ReportingTestSet("second")]
        Test.record(ts[1], pass)
        Test.record(ts[2], pass)
        @test any_problems(ts) === false
        Test.record(ts[2], fail)
        @test any_problems(ts) === true
    end
end

@testset "Timing" begin
    # Test start time
    ts = @testset ReportingTestSet begin
        @test true
    end 
    @test ts.start_time <= Dates.now()

    # Unit test time
    duration = 0.2
    ts = @testset ReportingTestSet begin
        @test (sleep(duration); true)
        @test (sleep(duration); true)
    end 

    @test ts.results[1].time_taken >= Millisecond(duration * 1000)
    @test ts.results[2].time_taken >= Millisecond(duration * 1000)
    @test ts.time_taken >= ts.results[1].time_taken + ts.results[2].time_taken
end

@testset "Struct equality checks" begin
    # Equality
    result = Pass(:test, 0, 0, 0)
    res1 = TestReports.ReportingResult(result, Millisecond(0))
    res2 = TestReports.ReportingResult(result, Millisecond(1))
    @test res1 == res2
    @test hash(res1) == hash(res2)

    # Inequality
    result1 = Pass(:test, 0, 0, 0)
    result2 = Pass(:test, 0, 0, 1)
    res1 = TestReports.ReportingResult(result1, Millisecond(0))
    res2 = TestReports.ReportingResult(result2, Millisecond(0))
    @test res1 != res2
    @test hash(res1) != hash(res2)
end

@testset "Custom testsets" begin
    # Abstract methods
    ts = @testset TestReportingTestSet "" begin
        @test true
    end
    @test TestReports.time_taken(ts) == Dates.Millisecond(0)
    @test TestReports.start_time(ts) isa Dates.DateTime
    @test TestReports.hostname(ts) == gethostname()
    @test TestReports.set_time_taken!(ts, Dates.Millisecond(1)) === nothing
    @test TestReports.set_start_time!(ts, Dates.now()) === nothing
    @test TestReports.time_taken(ts.results[1]) == Dates.Millisecond(0)

    # Test Packages
    test_package_expected_pass("CustomTestSet") # Tests all abstract methods for accessing testset fields
    test_package_expected_fail("NoResultsCustomTestSet")
    test_package_expected_fail("NoDescriptionCustomTestSet")
end

@testset "ispass" begin
    @test TestReports.ispass(Pass(:a, 0, 0, 0))
    @test !TestReports.ispass(Broken(:a, 0))
    @test TestReports.ispass(TestReports.ReportingResult(Pass(:a, 0, 0, 0), Dates.Millisecond(1)))
    @test !TestReports.ispass(TestReports.ReportingResult(Broken(:a, 0), Dates.Millisecond(1)))
end

@testset "testset kwargs are handled - happy path" begin
    ts = @testset ReportingTestSet "" begin
        @testset verbose=true showtiming=false "Verbose" begin
            @test true
            @testset "inner" begin
                @test 1+1 == 2
                sleep(1)
                @test true
            end
        end
    end
end
