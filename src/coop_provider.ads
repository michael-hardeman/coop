with Sparrow;   use Sparrow;
with Coop_Chat; use Coop_Chat;

package Coop_Provider is

   type Provider_Kind is (No_Provider, Openai_Compatible);

   function Read_Key (Path : Str) return Str;
   function  Kind  return Provider_Kind;
   function  Model return Str;
   procedure Complete (Talk : Conversation; Instructions : Str; Result : in out Reply);

end;
