with Sparrow;   use Sparrow;
with Coop_Chat; use Coop_Chat;

package Coop_Assistant is

   MAX_CHATS  : constant := 16;
   MAX_ROUNDS : constant := 10;

   function  Enabled return Boolean;
   procedure Say     (Chat, Text, Page, Scratch : Str; Events : in out Event_List);
   procedure Answer  (Chat, Decision, Scratch : Str;  Events : in out Event_List);
   procedure History (Chat : Str; Events : in out Event_List);
   procedure Reset   (Chat : Str);

end;
