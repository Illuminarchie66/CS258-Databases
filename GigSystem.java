import java.sql.Connection;
import java.sql.Statement;
import java.sql.Time;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.Savepoint;

import java.io.IOException;
import java.util.Properties;

import java.time.LocalDateTime;
import java.sql.Timestamp;
import java.util.Vector;
import java.util.Arrays;
import java.time.LocalDateTime;  
import java.time.format.DateTimeFormatter;

public class GigSystem {

    public static void main(String[] args) {

        // You should only need to fetch the connection details once
        // You might need to change this to either getSocketConnection() or getPortConnection() - see below
        Connection conn = getSocketConnection();

        boolean repeatMenu = true;
        
        while(repeatMenu){
            System.out.println("_________________________");
            System.out.println("________GigSystem________");
            System.out.println("_________________________");
            System.out.println("1: option1");
            System.out.println("2: option2");
            System.out.println("3: option3");
            System.out.println("4: option4");
            System.out.println("5: option5");
            System.out.println("6: option6");
            System.out.println("7: option7");
            System.out.println("8: option8");

            
            System.out.println("q: Quit");

            String menuChoice = readEntry("Please choose an option: ");

            if(menuChoice.length() == 0){
                //Nothing was typed (user just pressed enter) so start the loop again
                continue;
            }
            char option = menuChoice.charAt(0);

            /**
             * If you are going to implement a menu, you must read input before you call the actual methods
             * Do not read input from any of the actual option methods
             */
            switch(option){
                case '1':
                    String gigID = readEntry("Specify a gig ID: ");
                    printTable(option1(conn, Integer.parseInt(gigID)));
                    break;
                case '2':
                    // DateTimeFormatter formatter = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss");
                    // int[] actIDs = {1, 1, 3};
                    // int[] fees = {29000, 29000, 1000};
                    // LocalDateTime[] ontimes = {LocalDateTime.parse("2022-02-09 12:15:00", formatter), LocalDateTime.parse("2022-02-09 12:35:00", formatter), LocalDateTime.parse("2022-02-09 12:45:00", formatter)};
                    // int[] duration = {5,5,5};
                    //option2(conn, "Big Hall", "prac16", actIDs, fees, ontimes, duration, 5);

                    break;
                case '3':
                    String gigID2 = readEntry("Specify a gig ID: ");
                    String name = readEntry("Specify a name: ");
                    String email = readEntry("Specify a email: ");
                    String type = readEntry("Specify a ticket type: ");
                    option3(conn, Integer.parseInt(gigID2), name, email, type);
                    break;
                case '4':
                    String gigID3 = readEntry("Specify a gig ID: ");
                    String actname = readEntry("Specify a actname: ");
                    option4(conn, Integer.parseInt(gigID3), actname);
                    break;
                case '5':
                    printTable(option5(conn));
                    break;
                case '6':
                    printTable(option6(conn));
                    break;
                case '7':
                    printTable(option7(conn));
                    break;
                case '8':
                    printTable(option8(conn));
                    break;
                case 'q':
                    repeatMenu = false;
                    break;
                default: 
                    System.out.println("Invalid option");
            }
        }
    }


    /*
     * You should not change the names, input parameters or return types of any of the predefined methods in GigSystem.java
     * You may add extra methods if you wish (and you may overload the existing methods - as long as the original version is implemented)
     */

    /*
     * Calls a simple select statement of actname, the ontime and the ontime+duration (offtime) from the join of act and act_gig. 
     * Checks the condition that gigID is equal to the entered gigID.
     * Orders then by the ontime to give the line up.
     */
    public static String[][] option1(Connection conn, int gigID){
        String selectQuery = "SELECT actname, ontime, (ontime + (SELECT make_Interval(mins => (duration)))) AS offtime FROM act_gig JOIN act ON act_gig.actID=act.actID WHERE act_gig.gigID = ? ORDER BY ONTIME";
        try {
            PreparedStatement preparedStatement = conn.prepareStatement(selectQuery);
            preparedStatement.setInt(1, gigID);
            ResultSet lineUp = preparedStatement.executeQuery();
            
            String[][] temp = convertResultToStrings(lineUp);
            preparedStatement.close();
            return temp;
        } catch (SQLException e) {
            System.err.format("SQL State: %s\n%s\n", e.getSQLState(), e.getMessage());
            e.printStackTrace();
            return null;
        }
    }
    
    /*
     * We first set auto commit to false, so tha twe can make use of the rollback function effectively.
     * We define the prepare statements of inserting both into the gig and into the act_gig tables respectively.
     * We then proceed to set a save point so we can rollback to the intial state of the database in case the insert fails.
     * We collect the venueID from the venue table, using the venue name that is supplied.
     * We set the gig values, using the fact that the first ontime in the list is the first.
     * We also make use the the second parameter of the RETURN_GENERATED_KEYS so we can quickly gather the id of the gig we just inserted.
     * Next we proceed to loop through the arrays and assign the prepared statement each value from the arrays, and the gig id we gathered.
     * When we execute the update, we see how many rows are affected with the variable s. If s is 0, then no rows have been added.
     * This may happen due to a natural error on insertion (primary key/foreign key constraints) or it may be because of an overlap, found by a trigger in the SQL doc.
     * If an error is found, then we rollback as we should not insert anything at all.
     * Following this, we pull from function gigCheck(), and we know that if it gives 0, then the database is in a correct and valid state. 
     * The other possible values of stateGood are in reference to the various conditions and constraints on the database, which allowed for easier debugging.
     * If the state is not good, we rollback, undoing all of the inserts, otherwise we commit our changes.
     * We then proceed to finish by setting autocommit to true once more.
     */
    public static void option2(Connection conn, String venue, String gigTitle, int[] actIDs, int[] fees, LocalDateTime[] onTimes, int[] durations, int adultTicketPrice){
        try {
            conn.setAutoCommit(false);
            PreparedStatement gigInsertStatement = conn.prepareStatement("INSERT INTO gig VALUES (DEFAULT, ?, ?, ?, 'GoingAhead') ON CONFLICT DO NOTHING", Statement.RETURN_GENERATED_KEYS);
            PreparedStatement act_gigInsertStatement = conn.prepareStatement("INSERT INTO act_gig VALUES (?, ?, ?, ?, ?) ON CONFLICT DO NOTHING");

            Savepoint s1 = conn.setSavepoint();
            PreparedStatement venueIdRet = conn.prepareStatement("SELECT venueID FROM venue WHERE venue.venuename = ?");
            venueIdRet.setString(1, venue);
            ResultSet keys1 = venueIdRet.executeQuery();
            int venueId = Integer.parseInt(convertResultToStrings(keys1)[0][0]);
            gigInsertStatement.setInt(1, venueId);
            gigInsertStatement.setString(2, gigTitle);
            gigInsertStatement.setTimestamp(3, Timestamp.valueOf(onTimes[0]));
            gigInsertStatement.executeUpdate();
            ResultSet keys2 = gigInsertStatement.getGeneratedKeys(); 
            int id = Integer.parseInt(convertResultToStrings(keys2)[0][0]);
            
            PreparedStatement ticketMake = conn.prepareStatement("INSERT INTO gig_ticket VALUES (?, 'A', ?)");

            ticketMake.setInt(1, id);
            ticketMake.setInt(2, adultTicketPrice);
            ticketMake.executeUpdate();
            gigInsertStatement.close();
            venueIdRet.close();
            keys1.close();
            keys2.close();
            ticketMake.close();

            for (int i = 0; i < actIDs.length; i++) {
                act_gigInsertStatement.setInt(1, actIDs[i]);
                act_gigInsertStatement.setInt(2, id);
                act_gigInsertStatement.setInt(3, fees[i]);
                act_gigInsertStatement.setTimestamp(4, Timestamp.valueOf(onTimes[i]));
                act_gigInsertStatement.setInt(5, durations[i]);
                int s = act_gigInsertStatement.executeUpdate();
                if (s != 1){
                    conn.rollback(s1);
                    act_gigInsertStatement.close();
                    conn.setAutoCommit(true);
                    return;
                }
            }
            act_gigInsertStatement.close();

            PreparedStatement gigStateCheck = conn.prepareStatement("SELECT * FROM gigCheck()");
            int stateGood = Integer.parseInt(convertResultToStrings(gigStateCheck.executeQuery())[0][0]);
            System.out.println("State be like: " + stateGood);
            if (stateGood!=0){
                conn.rollback(s1);
            } else {
                conn.commit();
            }
            
            conn.setAutoCommit(true);
            
            gigStateCheck.close();

        } catch (SQLException e) {
            System.err.format("SQL State: %s\n%s\n", e.getSQLState(), e.getMessage());
            e.printStackTrace();
        }
    }

    /*
     * We call a procedure in the SQL document called option3(), that takes in the inputs.
     * The function's operations are explained there.
     */
    public static void option3(Connection conn, int gigid, String name, String email, String ticketType){
        try {
            PreparedStatement option3 = conn.prepareStatement("CALL option3(?, ?, ?, ?)");
            option3.setInt(1, gigid);
            option3.setString(2, name);
            option3.setString(3, email);
            option3.setString(4, ticketType);
            option3.executeUpdate();
            option3.close();
        } catch (SQLException e) {
            System.err.format("SQL State: %s\n%s\n", e.getSQLState(), e.getMessage());
            e.printStackTrace();
        }
    }

    /*
     * We call the result from option4() in the SQL document, which is either a 1 or a 0, defining whether we return a list of names or a null.
     * We perform the deletion within function of option4().
     * While it may be bad practise to alter the state of the database within a function, this would add a large amount of unnecessary data passing, as the 
     * only reason we return anything is to affect the Java output. This could be avoided if there is a nice way to return a null value or a table within SQL, 
     * but I could not get that to work. 
     * To convert to a single array, I used the custom function of convertToSingleCol() which uses the convertResultToString and takes the first column.
     * We finally can then go and proceed to list all of the customers affected by the cancellation of a gig through a simple select statement.
     */
    public static String[] option4(Connection conn, int gigID, String actName){
        try {
            PreparedStatement option4 = conn.prepareStatement("SELECT * FROM option4(?, ?)");
            option4.setInt(1, gigID);
            option4.setString(2, actName);
            ResultSet k = option4.executeQuery();
            int b = Integer.parseInt(convertResultToStrings(k)[0][0]);
            option4.close();
            k.close();
            if (b==1) {
                //return list of stuff
                PreparedStatement return4 = conn.prepareStatement("select distinct customeremail from ticket where ticket.gigid=? ORDER BY customeremail");
                return4.setInt(1, gigID);
                String[] emails = convertToSingleCol(return4.executeQuery());
                System.out.println(Arrays.toString(emails));

                return4.close();
                return emails;
            } else {
                //return null
                return null;
            }
        
        } catch (SQLException e) {
            System.err.format("SQL State: %s\n%s\n", e.getSQLState(), e.getMessage());
            e.printStackTrace();
            return null;
        }
    }

    /*
     * We select both the gigID and the function of summy() on gigID, which performs calculations to give the intended output.
     * The function to do this is explained within the SQL file.
     */
    public static String[][] option5(Connection conn){
        try {
            PreparedStatement ans = conn.prepareStatement("select gigid, summy(gigid) AS TicketsToSell from gig");
            ResultSet vals = ans.executeQuery();
            
            String[][] temp = convertResultToStrings(vals);
            ans.close();
            vals.close();
            return temp;
        } catch (SQLException e) {
            System.err.format("SQL State: %s\n%s\n", e.getSQLState(), e.getMessage());
            e.printStackTrace();
        }

        return null;
    }

    /*
     * We call all values from the option6() function. This is explained inside of the SQL document.
     */
    public static String[][] option6(Connection conn){
        try {
            PreparedStatement ans = conn.prepareStatement("select * from option6()");
            ResultSet vals = ans.executeQuery();

            String[][] temp = convertResultToStrings(vals);
            ans.close();
            vals.close();
            return temp;
        } catch (SQLException e) {
            System.err.format("SQL State: %s\n%s\n", e.getSQLState(), e.getMessage());
            e.printStackTrace();
        }
        return null;
    }

    /*
     * We call all values from the option7() function. This is explained inside of the SQL document.
     */
    public static String[][] option7(Connection conn){
        try {
            PreparedStatement ans = conn.prepareStatement("select * from option7()");
            ResultSet vals = ans.executeQuery();

            String[][] temp = convertResultToStrings(vals);
            ans.close();
            vals.close();
            return temp;
        } catch (SQLException e) {
            System.err.format("SQL State: %s\n%s\n", e.getSQLState(), e.getMessage());
            e.printStackTrace();
        }
        return null;
    }

    /*
     * We call all values from the option8() function. This is explained inside of the SQL document.
     */
    public static String[][] option8(Connection conn){
        try {
            PreparedStatement ans = conn.prepareStatement("select * from option8()");
            ResultSet vals = ans.executeQuery();

            String[][] temp = convertResultToStrings(vals);
            ans.close();
            vals.close();
            return temp;
        } catch (SQLException e) {
            System.err.format("SQL State: %s\n%s\n", e.getSQLState(), e.getMessage());
            e.printStackTrace();
        }
        return null;
    }

    /**
     * Prompts the user for input
     * @param prompt Prompt for user input
     * @return the text the user typed
     */

    private static String readEntry(String prompt) {
        
        try {
            StringBuffer buffer = new StringBuffer();
            System.out.print(prompt);
            System.out.flush();
            int c = System.in.read();
            while(c != '\n' && c != -1) {
                buffer.append((char)c);
                c = System.in.read();
            }
            return buffer.toString().trim();
        } catch (IOException e) {
            return "";
        }

    }
     
    /**
    * Gets the connection to the database using the Postgres driver, connecting via unix sockets
    * @return A JDBC Connection object
    */
    public static Connection getSocketConnection(){
        Properties props = new Properties();
        props.setProperty("socketFactory", "org.newsclub.net.unix.AFUNIXSocketFactory$FactoryArg");
        props.setProperty("socketFactoryArg",System.getenv("HOME") + "/cs258-postgres/postgres/tmp/.s.PGSQL.5432");
        Connection conn;
        try{
          conn = DriverManager.getConnection("jdbc:postgresql://localhost/cwk", props);
          return conn;
        }catch(Exception e){
            e.printStackTrace();
        }
        return null;
    }

    /**
     * Gets the connection to the database using the Postgres driver, connecting via TCP/IP port
     * @return A JDBC Connection object
     */
    public static Connection getPortConnection() {
        
        String user = "postgres";
        String passwrd = "password";
        Connection conn;

        try {
            Class.forName("org.postgresql.Driver");
        } catch (ClassNotFoundException x) {
            System.out.println("Driver could not be loaded");
        }

        try {
            conn = DriverManager.getConnection("jdbc:postgresql://127.0.0.1:5432/cwk?user="+ user +"&password=" + passwrd);
            return conn;
        } catch(SQLException e) {
            System.err.format("SQL State: %s\n%s\n", e.getSQLState(), e.getMessage());
            e.printStackTrace();
            System.out.println("Error retrieving connection");
            return null;
        }
    }
    
    public static String[][] convertResultToStrings(ResultSet rs){
        Vector<String[]> output = null;
        String[][] out = null;
        try {
            

            int columns = rs.getMetaData().getColumnCount();
            output = new Vector<String[]>();
            int rows = 0;
            while(rs.next()){
                String[] thisRow = new String[columns];
                for(int i = 0; i < columns; i++){
                    thisRow[i] = rs.getString(i+1);
                }
                output.add(thisRow);
                rows++;
            }
            // System.out.println(rows + " rows and " + columns + " columns");
            out = new String[rows][columns];
            for(int i = 0; i < rows; i++){
                out[i] = output.get(i);
            }
        } catch (Exception e) {
            e.printStackTrace();
        }
        return out;
    }

    /*
     * A very lazy way of getting a single column from a database for the oddly specific case of option4.
     */
    public static String[] convertToSingleCol(ResultSet rs){
        String[][] a = convertResultToStrings(rs);
        String[] n = new String[a.length];
        for (int i=0; i<a.length; i++){
            n[i] = a[i][0];
        }
        return n;
}

    public static void printTable(String[][] out){
        int numCols = out[0].length;
        int w = 20;
        int widths[] = new int[numCols];
        for(int i = 0; i < numCols; i++){
            widths[i] = w;
        }
        printTable(out,widths);
    }

    public static void printTable(String[][] out, int[] widths){
        for(int i = 0; i < out.length; i++){
            for(int j = 0; j < out[i].length; j++){
                System.out.format("%"+widths[j]+"s",out[i][j]);
                if(j < out[i].length - 1){
                    System.out.print(",");
                }
            }
            System.out.println();
        }
    }

}

//Values and inputs used for testing option2 and its various constraints. 

// DEFAULT CHECK
// int[] actIDs = {1, 1, 3};
// int[] fees = {29000, 29000, 1000};
// LocalDateTime[] ontimes = {LocalDateTime.parse("2022-02-09 12:15:00", formatter), LocalDateTime.parse("2022-02-09 12:35:00", formatter), LocalDateTime.parse("2022-02-09 12:45:00", formatter)};
// int[] duration = {5,5,5};
// option2(conn, "Cinema", "TestTitle", actIDs, fees, ontimes, duration, 5);

// VENUE 3 HOUR CHECK
// int[] actIDs = {1};
// int[] fees = {29000};
// LocalDateTime[] ontimes = {LocalDateTime.parse("2018-12-11 15:56:00", formatter)};
// int[] duration = {5};
// option2(conn, "Cinema", "TestTitle", actIDs, fees, ontimes, duration, 5);

// 20 MIN GAP CHECK
// int[] actIDs = {1, 1};
// int[] fees = {29000, 29000};
// LocalDateTime[] ontimes = {LocalDateTime.parse("2022-12-01 10:00:00", formatter), LocalDateTime.parse("2022-12-01 10:35:00", formatter)};
// int[] duration = {5, 10};
// option2(conn, "Cinema", "TestTitle", actIDs, fees, ontimes, duration, 5);

// MULTIPLE GIGS AT MULTIPLE LOCATIONS CHECK
// int[] actIDs = {5};
// int[] fees = {10000};
// LocalDateTime[] ontimes = {LocalDateTime.parse("2020-04-06 18:49:00", formatter)};
// int[] duration = {5};
// option2(conn, "Cinema", "TestTitle", actIDs, fees, ontimes, duration, 5);

// OVERLAP TEST
// int[] actIDs = {1, 2, 5};
// int[] fees = {10000, 69000, 420};
// LocalDateTime[] ontimes = {LocalDateTime.parse("2023-01-06 20:00:00", formatter), LocalDateTime.parse("2023-01-06 20:30:00", formatter), LocalDateTime.parse("2023-01-06 20:45:00", formatter)};
// int[] duration = {30, 30, 30};
// option2(conn, "Cinema", "TestTitle", actIDs, fees, ontimes, duration, 5);

//PAST MIDNIGHT TEST
//int[] actIDs = {1, 2, 5};
// int[] fees = {10000, 69000, 420};
// LocalDateTime[] ontimes = {LocalDateTime.parse("2023-01-06 23:00:00", formatter), LocalDateTime.parse("2023-01-06 23:31:00", formatter), LocalDateTime.parse("2023-01-07 00:02:00", formatter)};
// int[] duration = {30, 30, 30};
// option2(conn, "Big Hall", "prac2", actIDs, fees, ontimes, duration, 5);