with Sparrow.Telemetry; use Sparrow.Telemetry;

package body Coop_Audit is

   function Kept (Text : Str) return Str
      is (if Text'Length <= MAX_FIELD then Text
          else Text (Text'First..Text'First + MAX_FIELD - 1) & " [cut "
               & Trim (Image (Long (Text'Length - MAX_FIELD)), Both) & " bytes]");

   function Tag_Of (Chat : Str) return Str is
      VALUE : constant Long := Long (Sparrow.Hash (Chat)) mod 16#100_0000#;
      DIGITS_HEX : constant Str := "0123456789abcdef";
      Result : Str (1..6);
      Rest   : Long := VALUE;
      begin
         for I in reverse Result'Range loop
            Result (I) := DIGITS_HEX (Integer (Rest mod 16) + 1);
            Rest       := Rest / 16;
         end loop;
         return Result;
      end;

   procedure User_Said (User, Chat, Text, Page : Str) is
      begin
         Info ("clippy user said", Field ("chat", Tag_Of (Chat)), Field ("user", User), Field ("page", Page),
               Field ("text", Kept (Text)));
      end;

   procedure User_Decided (User, Chat, Decision : Str) is
      begin
         Info ("clippy user decided", Field ("chat", Tag_Of (Chat)), Field ("user", User), Field ("decision", Decision));
      end;

   procedure User_Reset (User, Chat : Str) is
      begin
         Info ("clippy user reset", Field ("chat", Tag_Of (Chat)), Field ("user", User));
      end;

   procedure Clippy_Said (Tag, Text : Str) is
      begin
         Info ("clippy said", Field ("chat", Tag), Field ("text", Kept (Text)));
      end;

   procedure Tool_Asked (Tag, Tool, Arguments : Str) is
      begin
         Info ("clippy tool asked", Field ("chat", Tag), Field ("tool", Tool), Field ("arguments", Kept (Arguments)));
      end;

   procedure Tool_Ran (Tag, Tool, Arguments, Approval, Result : Str) is
      begin
         Info ("clippy tool ran", Field ("chat", Tag), Field ("tool", Tool), Field ("approval", Approval),
               Field ("arguments", Kept (Arguments)), Field ("result", Kept (Result)));
      end;

   procedure Tool_Denied (Tag, Tool, Arguments : Str) is
      begin
         Info ("clippy tool denied", Field ("chat", Tag), Field ("tool", Tool), Field ("arguments", Kept (Arguments)));
      end;

   procedure Tool_Dropped (Tag, Tool, Reason : Str) is
      begin
         Info ("clippy tool dropped", Field ("chat", Tag), Field ("tool", Tool), Field ("reason", Reason));
      end;

   procedure Tool_Refused (Tag, Tool, Arguments, Reason : Str) is
      begin
         Info ("clippy tool refused", Field ("chat", Tag), Field ("tool", Tool), Field ("reason", Reason),
               Field ("arguments", Kept (Arguments)));
      end;

end;
