package body Coop_Settings is

   ROOT   : constant Str := Sparrow.Environment ("COOP_ROOT", Default => "");
   FOLDER : constant Str := (if ROOT'Length > 0 then ROOT & "/config" else Sparrow.Environment ("HOME") & "/.config/coop");

   function Setting_File (Name : Str) return Str is (FOLDER & "/" & Name);

   function Database_File return Str
      is (Sparrow.Environment ("COOP_DATABASE", Default => (if ROOT'Length > 0 then ROOT & "/coop.db" else Setting_File ("coop.db"))));

end;
