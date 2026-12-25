with Sparrow;   use Sparrow;
with Coop_Chat; use Coop_Chat;

package Coop_Openai is

   MAX_TOKENS : constant := 4_096;
   TIMEOUT    : constant := 120_000;

   procedure Complete (Base_Url, Key, Model : Str; Talk : Conversation; Instructions : Str; Result : in out Reply);

end;
