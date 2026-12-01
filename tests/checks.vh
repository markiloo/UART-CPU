    task check;
        input condition;
        input [8*120-1:0] message;
        begin
            if (condition !== 1'b1) begin
                $display("FAIL [%m] at %0t: %0s", $time, message);
                $stop;
            end
        end
    endtask

    initial begin
        #100_000_000;
        check(1'b0, "simulation watchdog expired");
    end
