with Sparrow; use Sparrow;

package Coop_Audit is

   MAX_FIELD : constant := 16_384;

   function Tag_Of (Chat : Str) return Str;

   procedure User_Said    (User, Chat, Text, Page : Str);
   procedure User_Decided (User, Chat, Decision : Str);
   procedure User_Reset   (User, Chat : Str);

   procedure Clippy_Said  (Tag, Text : Str);
   procedure Tool_Asked   (Tag, Tool, Arguments : Str);
   procedure Tool_Ran     (Tag, Tool, Arguments, Approval, Result : Str);
   procedure Tool_Denied  (Tag, Tool, Arguments : Str);
   procedure Tool_Dropped (Tag, Tool, Reason : Str);
   procedure Tool_Refused (Tag, Tool, Arguments, Reason : Str);

end;
