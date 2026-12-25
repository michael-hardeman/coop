with Sparrow; use Sparrow;

package Coop_Units is

   MAX_UNIT_SIZE : constant := 65_536;
   MAX_BASE_SIZE : constant := 64;
   LOG_LINES     : constant := 200;
   REASON_LINES  : constant := 40;
   REASON_SIZE   : constant := 300;

   Unit_Error : exception;

   type Unit_Kind is (Container_Unit, Pod_Unit, Network_Unit, Volume_Unit, Kube_Unit, Image_Unit, Build_Unit);

   type Unit_State is record
         Load      : Str_Unbound;
         Active    : Str_Unbound;
         Sub       : Str_Unbound;
         Result    : Str_Unbound;
         Restarts  : Str_Unbound;
         Since     : Str_Unbound;
         Exit_Code : Str_Unbound;
         Container : Str_Unbound;
         Status    : Str_Unbound;
         Ports     : Str_Unbound;
         Problem   : Str_Unbound;
      end record;

   type Lamp is (Lamp_Off, Lamp_On, Lamp_Busy, Lamp_Bad);

   function Lamp_Of  (State : Unit_State) return Lamp;
   function Describe (State : Unit_State) return Str;
   function Troubled (State : Unit_State) return Boolean;

   type Name_List  is array (Positive range <>) of Str_Unbound;
   type State_List is array (Positive range <>) of Unit_State;

   function Directory   return Str;
   function Extension   (Kind : Unit_Kind)       return Str;
   function Has_Kind    (File_Name : Str)        return Boolean;
   function Kind_Of     (File_Name : Str)        return Unit_Kind;
   function Valid_Base  (Base : Str)             return Boolean;
   function Valid_Name  (File_Name : Str)        return Boolean;
   function Service_Of  (File_Name : Str)        return Str;
   function Unit_Exists (File_Name : Str)        return Boolean;
   function Read        (File_Name : Str)        return Str;
   function Names                                return Name_List;
   function States      (Units : Name_List)      return State_List;
   function Skeleton    (Base : Str; Kind : Unit_Kind) return Str;
   function Normalize   (Content : Str)          return Str;

   function Missing_Folders (Content : Str) return Str;

   procedure Write   (File_Name, Content : Str);
   procedure Remove  (File_Name : Str);
   procedure Reload  (Output : in out Buffer; Succeeded : in out Boolean);
   procedure Control (Action, File_Name : Str; Output : in out Buffer; Succeeded : in out Boolean);
   procedure Logs    (File_Name : Str; Output : in out Buffer);
   procedure Check   (File_Name, Content, Scratch : Str; Output : in out Buffer; Valid : in out Boolean);

end;
