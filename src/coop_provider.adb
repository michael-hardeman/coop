with Coop_Settings;
with Coop_Openai;

package body Coop_Provider is

   function Read_Key (Path : Str) return Str is
      begin
         if not Is_File (Path) or else Size (Path) > 4_096 then return ""; end if;
         declare
            Text : Str (1..Natural (Size (Path)));
            GOT  : constant Natural := Read_Part (Path, 0, Text'Address, Text'Length);
            Last : Natural          := GOT;
         begin
            while Last > 0 and then Text (Last) in LF | CR | ' ' | HT loop
               Last := Last - 1;
            end loop;
            return Text (1..Last);
         end;
      end;

   NAME : constant Str := Sparrow.Environment ("COOP_PROVIDER", Default => "openai");
   KEY  : constant Str :=
      Read_Key (Sparrow.Environment ("COOP_API_KEY_FILE", Default => Coop_Settings.Setting_File ("api.key")));
   BASE : constant Str := Sparrow.Environment ("COOP_BASE_URL", Default => "");
   USED : constant Str := Sparrow.Environment ("COOP_MODEL",    Default => "");

   function Kind return Provider_Kind
      is (if KEY'Length = 0 or BASE'Length = 0 or USED'Length = 0 then No_Provider
          elsif NAME = "openai" then Openai_Compatible
          else No_Provider);

   function Model return Str is (USED);

   procedure Complete (Talk : Conversation; Instructions : Str; Result : in out Reply) is
      begin
         case Kind is
            when Openai_Compatible =>
               Coop_Openai.Complete (BASE, KEY, USED, Talk, Instructions, Result);
            when No_Provider =>
               Result.Stop    := Failed;
               Result.Failure := To_Str_Unbound ("No assistant provider is configured.");
         end case;
      end;

end;
